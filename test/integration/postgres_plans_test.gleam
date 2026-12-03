//// The plans repositories against a real PostgreSQL with the migrations
//// applied. They run only when TEST_DATABASE_URL is set (`make test-db`);
//// otherwise every test here passes without touching a database.

import envoy
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/list
import gleam/option.{None, Some}
import gleam/time/timestamp
import modules/payments/infra/mock/mock_payment_gateway
import modules/plans/application/dto.{HandleWebhookInput}
import modules/plans/application/usecases/handle_webhook.{Stores}
import modules/plans/contract/payment_gateway.{
  CheckoutCompleted, GatewayEvent, PaymentFailed,
}
import modules/plans/domain/billing_customer.{BillingCustomer}
import modules/plans/domain/errors
import modules/plans/domain/payment_event
import modules/plans/domain/payment_event_repository.{
  type PaymentEventRepository, PaymentEventRepository,
}
import modules/plans/domain/plan.{
  FeatureBool, FeatureInt, FeatureList, FeatureObject, FeatureString, NewPlan,
  PlanChanges,
}
import modules/plans/domain/subscription
import modules/plans/infra/persistence/pg_billing_customer_repository
import modules/plans/infra/persistence/pg_payment_event_repository
import modules/plans/infra/persistence/pg_plan_repository
import modules/plans/infra/persistence/pg_subscription_repository
import pog
import shared/domain/error
import shared/infra/persistence/postgres

/// Runs `run` with a clean database, or does nothing without one.
fn with_db(run: fn(pog.Connection) -> Nil) -> Nil {
  case envoy.get("TEST_DATABASE_URL") {
    Error(Nil) -> Nil
    Ok(url) -> {
      let name = process.new_name("plans_integration")
      let assert Ok(config) = pog.url_config(name, url)
      let assert Ok(started) = config |> pog.pool_size(2) |> pog.start
      let db = started.data
      let assert Ok(_) =
        pog.query(
          "TRUNCATE payment_events, subscriptions, billing_customers, plans, users
           RESTART IDENTITY CASCADE",
        )
        |> pog.execute(db)
      run(db)
    }
  }
}

fn insert_user(db: pog.Connection, email: String) -> Int {
  let assert Ok(pog.Returned(rows: [id], ..)) =
    pog.query(
      "INSERT INTO users (name, email, source) VALUES ('Ana', $1, 'LOCAL') RETURNING id",
    )
    |> pog.parameter(pog.text(email))
    |> pog.returning(decode.field(0, decode.int, decode.success))
    |> pog.execute(db)
  id
}

fn new_plan(slug: String, sort_order: Int) -> plan.Plan {
  let assert Ok(created) =
    plan.create(NewPlan(
      name: "Pro",
      slug:,
      description: Some("All features"),
      price_cents: Some(4990),
      currency: None,
      billing_interval: "monthly",
      features: Some(
        FeatureObject([
          #("export", FeatureBool(True)),
          #("seats", FeatureInt(5)),
          #("tier", FeatureString("gold")),
          #("regions", FeatureList([FeatureString("br"), FeatureString("us")])),
        ]),
      ),
      sort_order: Some(sort_order),
      gateway_price_id: Some("price_" <> slug),
      gateway_name: "stripe",
    ))
  created
}

pub fn plans_round_trip_through_postgres_test() {
  use db <- with_db
  let plans = pg_plan_repository.new(db)

  let assert Ok(pro) = plans.add(new_plan("pro", 2))
  let assert Ok(basic) = plans.add(new_plan("basic", 1))
  assert plan.id(pro) == 1
  let s = plan.snapshot(pro)
  assert s.currency == "BRL"
  assert s.billing_interval == plan.Monthly
  assert plan.has_feature(pro, "export")
  assert plan.has_feature(pro, "regions")
  assert option.is_some(s.updated_at)

  // The slug is unique.
  let assert Error(conflict) = plans.add(new_plan("pro", 3))
  assert conflict.message == "Plan already exists"

  let assert Ok(found) = plans.get_by_slug("pro")
  assert plan.snapshot(found).features == s.features
  assert plans.get_by_id(42) == Error(errors.plan_not_found())

  let assert Ok(changed) =
    plan.apply(
      found,
      PlanChanges(
        ..plan.no_changes,
        name: Some("Pro+"),
        billing_interval: Some("yearly"),
      ),
    )
  let assert Ok(saved) = plans.save(changed)
  assert plan.snapshot(saved).name == "Pro+"
  assert plan.snapshot(saved).billing_interval == plan.Yearly

  let assert Ok(_) = plans.save(plan.deactivate(basic))
  let assert Ok(active) = plans.list_active()
  assert list.map(active, plan.slug) == ["pro"]
}

pub fn subscriptions_are_found_by_every_reference_test() {
  use db <- with_db
  let user_id = insert_user(db, "ana@example.com")
  let assert Ok(pro) = pg_plan_repository.new(db).add(new_plan("pro", 1))
  let subscriptions = pg_subscription_repository.new(db)

  let assert Ok(pending) =
    subscriptions.add(subscription.start_checkout(
      user_id:,
      plan_id: plan.id(pro),
      gateway_name: "stripe",
      gateway_customer_id: "cus_1",
      checkout_session_id: Some("cs_1"),
    ))
  assert subscription.id(pending) == 1

  // Pending checkouts do not grant access but are still open.
  assert subscriptions.get_active_by_user_id(user_id)
    == Error(errors.active_subscription_not_found())
  let assert Ok(open) =
    subscriptions.get_open_by_gateway_customer_id("stripe", "cus_1")
  assert subscription.id(open) == 1
  let assert Ok(by_session) =
    subscriptions.get_by_checkout_session_id("stripe", "cs_1")
  assert subscription.id(by_session) == 1

  let period_end = timestamp.from_unix_seconds(1_800_000_000)
  let assert Ok(active) =
    pending
    |> subscription.activate(Some("sub_1"))
    |> subscription.confirm_payment(None, Some(period_end))
    |> subscriptions.save
  assert subscription.snapshot(active).current_period_end == Some(period_end)

  let assert Ok(entitled) = subscriptions.get_active_by_user_id(user_id)
  assert subscription.gateway_subscription_id(entitled) == Some("sub_1")
  let assert Ok(_) =
    subscriptions.get_by_gateway_subscription_id("stripe", "sub_1")
  assert subscriptions.get_by_gateway_subscription_id("mock", "sub_1")
    == Error(errors.subscription_not_found())

  let canceled_at = timestamp.from_unix_seconds(1_800_000_100)
  let assert Ok(canceled) =
    subscriptions.save(subscription.cancel(entitled, canceled_at))
  assert subscription.snapshot(canceled).canceled_at == Some(canceled_at)
  assert subscriptions.get_open_by_gateway_customer_id("stripe", "cus_1")
    == Error(errors.subscription_not_found())
}

pub fn the_event_log_is_idempotent_and_lockable_test() {
  use db <- with_db
  let events = pg_payment_event_repository.new(db)
  let event =
    payment_event.create(
      gateway_name: "stripe",
      gateway_event_id: "evt_1",
      event_type: "checkout_completed",
      payload: "{\"id\": \"evt_1\"}",
    )

  let assert Ok(Nil) = events.add_if_absent(event)
  let assert Ok(Nil) = events.add_if_absent(event)
  // An unparseable body is stored as {}.
  let assert Ok(Nil) =
    events.add_if_absent(payment_event.create(
      gateway_name: "stripe",
      gateway_event_id: "evt_2",
      event_type: "unknown",
      payload: "not json",
    ))
  let assert Ok(garbage) = events.get_by_gateway_event_id("stripe", "evt_2")
  assert garbage.payload == "{}"

  let tx =
    postgres.transaction(db, fn(conn) { pg_payment_event_repository.new(conn) })
  let assert Ok(Nil) =
    tx(fn(in_tx) {
      let assert Ok(logged) = in_tx.lock_by_gateway_event_id("stripe", "evt_1")
      assert logged.payload == "{\"id\": \"evt_1\"}"
      in_tx.save(payment_event.mark_processed(logged, timestamp.system_time()))
    })

  let assert Ok(processed) = events.get_by_gateway_event_id("stripe", "evt_1")
  assert processed.processed
  assert option.is_some(processed.processed_at)
  assert events.get_by_gateway_event_id("stripe", "evt_9")
    == Error(errors.payment_event_not_found())
}

pub fn billing_customers_are_unique_per_user_and_gateway_test() {
  use db <- with_db
  let user_id = insert_user(db, "ana@example.com")
  let customers = pg_billing_customer_repository.new(db)
  let customer =
    BillingCustomer(
      user_id:,
      gateway_name: "stripe",
      gateway_customer_id: "cus_1",
    )

  assert customers.find(user_id, "stripe")
    == Error(errors.billing_customer_not_found())
  let assert Ok(Nil) = customers.add(customer)
  assert customers.find(user_id, "stripe") == Ok(customer)
  let assert Error(duplicate) = customers.add(customer)
  assert duplicate.message == "BillingCustomer already exists"
}

pub fn a_failed_webhook_rolls_back_and_the_retry_applies_it_test() {
  use db <- with_db
  let user_id = insert_user(db, "ana@example.com")
  let assert Ok(pro) = pg_plan_repository.new(db).add(new_plan("pro", 1))
  let subscriptions = pg_subscription_repository.new(db)
  let assert Ok(_) =
    subscriptions.add(subscription.start_checkout(
      user_id:,
      plan_id: plan.id(pro),
      gateway_name: "stripe",
      gateway_customer_id: "cus_1",
      checkout_session_id: Some("cs_1"),
    ))
  let deps =
    handle_webhook.Deps(
      events: pg_payment_event_repository.new(db),
      in_tx: postgres.transaction(db, fn(conn) {
        Stores(
          subscriptions: pg_subscription_repository.new(conn),
          events: pg_payment_event_repository.new(conn),
          plans: pg_plan_repository.new(conn),
        )
      }),
      log_info: fn(_) { Nil },
      log_warning: fn(_) { Nil },
      gateway: mock_payment_gateway.billing(mock_payment_gateway.start("stripe")),
    )
  let deliver = fn(deps, id, kind) {
    handle_webhook.execute(
      deps,
      HandleWebhookInput(
        gateway_name: "stripe",
        event: GatewayEvent(
          gateway_event_id: id,
          kind:,
          raw_payload: "{}",
          occurred_at: None,
        ),
      ),
    )
  }

  let assert Ok(Nil) =
    deliver(
      deps,
      "evt_1",
      CheckoutCompleted(
        checkout_session_ref: Some("cs_1"),
        customer_ref: Some("cus_1"),
        subscription_ref: Some("sub_1"),
        paid: True,
      ),
    )
  let assert Ok(active) = subscriptions.get_active_by_user_id(user_id)
  assert subscription.gateway_subscription_id(active) == Some("sub_1")

  // The transaction fails after the subscription changed: nothing is kept.
  let failing =
    handle_webhook.Deps(
      ..deps,
      in_tx: postgres.transaction(db, fn(conn) {
        let real = pg_payment_event_repository.new(conn)
        Stores(
          subscriptions: pg_subscription_repository.new(conn),
          events: payment_event_repository_failing_save(real),
          plans: pg_plan_repository.new(conn),
        )
      }),
      gateway: mock_payment_gateway.billing(mock_payment_gateway.start("stripe")),
    )
  let failed_kind =
    PaymentFailed(subscription_ref: Some("sub_1"), failure_reason: None)
  let assert Error(_) = deliver(failing, "evt_2", failed_kind)
  let assert Ok(still_active) = subscriptions.get_by_id(1)
  assert subscription.status(still_active) == subscription.Active
  let assert Ok(logged) =
    pg_payment_event_repository.new(db).get_by_gateway_event_id(
      "stripe",
      "evt_2",
    )
  assert !logged.processed
  assert logged.error == Some("boom")

  let assert Ok(Nil) = deliver(deps, "evt_2", failed_kind)
  let assert Ok(past_due) = subscriptions.get_by_id(1)
  assert subscription.status(past_due) == subscription.PastDue
}

fn payment_event_repository_failing_save(
  real: PaymentEventRepository,
) -> PaymentEventRepository {
  PaymentEventRepository(..real, save: fn(_) { Error(error.internal("boom")) })
}
