import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/order
import gleam/result
import gleam/time/timestamp
import modules/plans/domain/billing_customer.{type BillingCustomer}
import modules/plans/domain/billing_customer_repository.{
  type BillingCustomerRepository, BillingCustomerRepository,
}
import modules/plans/domain/errors
import modules/plans/domain/payment_event.{type PaymentEvent, PaymentEvent}
import modules/plans/domain/payment_event_repository.{
  type PaymentEventRepository, PaymentEventRepository,
}
import modules/plans/domain/plan.{type Plan, PlanSnapshot}
import modules/plans/domain/plan_repository.{type PlanRepository, PlanRepository}
import modules/plans/domain/subscription.{
  type Subscription, type SubscriptionStatus, SubscriptionSnapshot,
}
import modules/plans/domain/subscription_repository.{
  type SubscriptionRepository, SubscriptionRepository,
}
import shared/domain/error.{type AppError}
import support/table.{type Table}

pub type PlansTables {
  PlansTables(
    plans: Table(Plan),
    subscriptions: Table(Subscription),
    events: Table(PaymentEvent),
    customers: Table(BillingCustomer),
  )
}

pub fn tables() -> PlansTables {
  PlansTables(
    plans: table.new(),
    subscriptions: table.new(),
    events: table.new(),
    customers: table.new(),
  )
}

/// What a transaction over these tables must restore on rollback.
pub fn checkpoints(tables: PlansTables) -> List(fn() -> Nil) {
  [
    table.checkpoint(tables.plans),
    table.checkpoint(tables.subscriptions),
    table.checkpoint(tables.events),
    table.checkpoint(tables.customers),
  ]
}

pub fn plan_repository(tables: PlansTables) -> PlanRepository {
  let rows = tables.plans
  let find = fn(matches) {
    table.values(rows)
    |> list.find(fn(row) { matches(plan.snapshot(row)) })
    |> result.replace_error(errors.plan_not_found())
  }
  PlanRepository(
    add: fn(new_plan) {
      let s = plan.snapshot(new_plan)
      case find(fn(row) { row.slug == s.slug }) {
        Ok(_) -> Error(error.conflict("Plan already exists"))
        Error(_) -> {
          let id = table.next_id(rows)
          let stored =
            plan.restore(PlanSnapshot(..s, id:, updated_at: Some(s.created_at)))
          table.put(rows, int.to_string(id), stored)
          Ok(stored)
        }
      }
    },
    save: fn(changed) {
      let s = plan.snapshot(changed)
      use _ <- result.map(find(fn(row) { row.id == s.id }))
      let stored =
        plan.restore(
          PlanSnapshot(..s, updated_at: Some(timestamp.system_time())),
        )
      table.put(rows, int.to_string(s.id), stored)
      stored
    },
    get_by_id: fn(id) { find(fn(row) { row.id == id }) },
    get_by_slug: fn(slug) { find(fn(row) { row.slug == slug }) },
    get_by_gateway_price_id: fn(gateway_name, price_id) {
      find(fn(row) {
        row.gateway_name == gateway_name
        && row.gateway_price_id == Some(price_id)
      })
    },
    list_active: fn() {
      table.values(rows)
      |> list.filter(fn(row) { plan.snapshot(row).active })
      |> list.sort(fn(a, b) {
        let a = plan.snapshot(a)
        let b = plan.snapshot(b)
        case int.compare(a.sort_order, b.sort_order) {
          order.Eq -> int.compare(a.id, b.id)
          other -> other
        }
      })
      |> Ok
    },
  )
}

pub fn subscription_repository(tables: PlansTables) -> SubscriptionRepository {
  let rows = tables.subscriptions
  let first = fn(matches, not_found: AppError) {
    table.values(rows)
    |> list.map(subscription.snapshot)
    |> list.filter(matches)
    |> list.sort(fn(a, b) { int.compare(a.id, b.id) })
    |> list.first
    |> result.map(subscription.restore)
    |> result.replace_error(not_found)
  }
  let in_statuses = fn(statuses: List(SubscriptionStatus)) {
    fn(row: subscription.SubscriptionSnapshot) {
      list.contains(statuses, row.status)
    }
  }
  let not_found = errors.subscription_not_found()

  SubscriptionRepository(
    add: fn(new_subscription) {
      let id = table.next_id(rows)
      let s = subscription.snapshot(new_subscription)
      let stored =
        subscription.restore(
          SubscriptionSnapshot(..s, id:, updated_at: Some(s.created_at)),
        )
      table.put(rows, int.to_string(id), stored)
      Ok(stored)
    },
    save: fn(changed) {
      let s = subscription.snapshot(changed)
      use _ <- result.map(first(fn(row) { row.id == s.id }, not_found))
      let stored =
        subscription.restore(
          SubscriptionSnapshot(..s, updated_at: Some(timestamp.system_time())),
        )
      table.put(rows, int.to_string(s.id), stored)
      stored
    },
    get_by_id: fn(id) { first(fn(row) { row.id == id }, not_found) },
    get_active_by_user_id: fn(user_id) {
      first(
        fn(row) {
          row.user_id == user_id
          && in_statuses(subscription.entitled_statuses)(row)
        },
        errors.active_subscription_not_found(),
      )
    },
    get_by_gateway_subscription_id: fn(gateway_name, id) {
      first(
        fn(row) {
          row.gateway_name == gateway_name
          && row.gateway_subscription_id == Some(id)
        },
        not_found,
      )
    },
    get_by_checkout_session_id: fn(gateway_name, session_id) {
      first(
        fn(row) {
          row.gateway_name == gateway_name
          && row.checkout_session_id == Some(session_id)
        },
        not_found,
      )
    },
    get_open_by_gateway_customer_id: fn(gateway_name, customer_id) {
      first(
        fn(row) {
          row.gateway_name == gateway_name
          && row.gateway_customer_id == Some(customer_id)
          && in_statuses(subscription.open_statuses)(row)
        },
        not_found,
      )
    },
    expire_incomplete_before: fn(before) {
      let stale =
        table.values(rows)
        |> list.filter(fn(row) {
          let s = subscription.snapshot(row)
          s.status == subscription.Incomplete
          && timestamp.compare(s.created_at, before) == order.Lt
        })
      list.each(stale, fn(row) {
        let s = subscription.snapshot(row)
        table.put(
          rows,
          int.to_string(s.id),
          subscription.restore(
            SubscriptionSnapshot(..s, status: subscription.Expired),
          ),
        )
      })
      Ok(list.length(stale))
    },
  )
}

pub fn payment_event_repository(tables: PlansTables) -> PaymentEventRepository {
  let rows = tables.events
  let key = fn(gateway_name, gateway_event_id) {
    gateway_name <> "|" <> gateway_event_id
  }
  let get = fn(gateway_name, gateway_event_id) {
    table.get(rows, key(gateway_name, gateway_event_id))
    |> result.replace_error(errors.payment_event_not_found())
  }
  PaymentEventRepository(
    add_if_absent: fn(event) {
      let event_key = key(event.gateway_name, event.gateway_event_id)
      case table.get(rows, event_key) {
        Ok(_) -> Nil
        Error(Nil) ->
          table.put(
            rows,
            event_key,
            PaymentEvent(..event, id: table.next_id(rows)),
          )
      }
      Ok(Nil)
    },
    lock_by_gateway_event_id: get,
    get_by_gateway_event_id: get,
    save: fn(event) {
      use stored <- result.map(get(event.gateway_name, event.gateway_event_id))
      table.put(
        rows,
        key(event.gateway_name, event.gateway_event_id),
        PaymentEvent(..event, id: stored.id, created_at: stored.created_at),
      )
    },
  )
}

pub fn billing_customer_repository(
  tables: PlansTables,
) -> BillingCustomerRepository {
  let rows = tables.customers
  BillingCustomerRepository(
    find: fn(user_id, gateway_name) {
      table.get(rows, int.to_string(user_id) <> "|" <> gateway_name)
      |> result.replace_error(errors.billing_customer_not_found())
    },
    add: fn(customer) {
      let customer_key =
        int.to_string(customer.user_id) <> "|" <> customer.gateway_name
      case table.get(rows, customer_key) {
        Ok(_) -> Error(error.conflict("BillingCustomer already exists"))
        Error(Nil) -> Ok(table.put(rows, customer_key, customer))
      }
    },
  )
}
