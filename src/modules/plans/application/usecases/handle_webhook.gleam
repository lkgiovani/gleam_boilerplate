import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/time/timestamp
import modules/plans/application/dto.{type HandleWebhookInput}
import modules/plans/application/mappers
import modules/plans/contract/payment_gateway.{
  type GatewayEvent, type PaymentGateway, CheckoutCompleted, PaymentFailed,
  PaymentSucceeded, SubscriptionCanceled, SubscriptionUpdated, Unknown,
}
import modules/plans/domain/errors
import modules/plans/domain/payment_event
import modules/plans/domain/payment_event_repository.{
  type PaymentEventRepository,
}
import modules/plans/domain/plan
import modules/plans/domain/plan_repository.{type PlanRepository}
import modules/plans/domain/subscription.{type Subscription}
import modules/plans/domain/subscription_repository.{type SubscriptionRepository}
import shared/domain/error.{type AppError}

/// The repositories bound to the connection of the webhook transaction. The
/// subscriptions it loads stay locked until the transaction ends, so two
/// events about one subscription are applied one after the other.
pub type Stores {
  Stores(
    subscriptions: SubscriptionRepository,
    events: PaymentEventRepository,
    plans: PlanRepository,
  )
}

/// What is left to do once the transaction committed.
pub type FollowUp {
  /// A second paid subscription of a user who already had one: it was
  /// canceled locally and is canceled at the gateway too.
  CancelAtGateway(subscription_id: Int, gateway_subscription_id: String)
}

pub type Deps {
  Deps(
    events: PaymentEventRepository,
    /// Runs the work in one transaction: `Ok` commits, `Error` rolls back.
    in_tx: fn(fn(Stores) -> Result(List(FollowUp), AppError)) ->
      Result(List(FollowUp), AppError),
    gateway: PaymentGateway,
    log_info: fn(String) -> Nil,
    log_warning: fn(String) -> Nil,
  )
}

type Lookup =
  Option(fn() -> Result(Subscription, AppError))

/// Applies a gateway event to the local subscription.
///
/// Each event is applied at most once: it is logged first, then the state
/// change and the "processed" mark are committed in one transaction. If the
/// change fails nothing is marked processed, so the gateway retry applies it.
///
/// Gateways deliver late and out of order, so an event changes nothing when
/// it is older than the last one applied to the subscription, and a canceled
/// subscription stays canceled.
pub fn execute(deps: Deps, input: HandleWebhookInput) -> Result(Nil, AppError) {
  let event = input.event
  let gateway_name = input.gateway_name
  use <- bool.guard(
    event.gateway_event_id == "",
    Error(errors.invalid_gateway_event()),
  )

  use _ <- result.try(
    deps.events.add_if_absent(payment_event.create(
      gateway_name:,
      gateway_event_id: event.gateway_event_id,
      event_type: payment_gateway.event_type(event.kind),
      payload: event.raw_payload,
    )),
  )

  let applied =
    deps.in_tx(fn(stores) {
      use logged <- result.try(stores.events.lock_by_gateway_event_id(
        gateway_name,
        event.gateway_event_id,
      ))
      // A duplicate delivery.
      use <- bool.guard(logged.processed, Ok([]))
      use follow_ups <- result.try(apply(deps, stores, gateway_name, event))
      use _ <- result.map(
        stores.events.save(payment_event.mark_processed(
          logged,
          timestamp.system_time(),
        )),
      )
      follow_ups
    })

  case applied {
    Ok(follow_ups) -> {
      list.each(follow_ups, run_follow_up(deps, _))
      Ok(Nil)
    }
    Error(err) -> {
      record_failure(deps, gateway_name, event.gateway_event_id, err)
      Error(err)
    }
  }
}

/// Routes the canonical event to the subscription behavior it describes.
fn apply(
  deps: Deps,
  stores: Stores,
  gateway_name: String,
  event: GatewayEvent,
) -> Result(List(FollowUp), AppError) {
  let subscriptions = stores.subscriptions
  let by_gateway_subscription = fn(ref) {
    use id <- option.map(present(ref))
    fn() { subscriptions.get_by_gateway_subscription_id(gateway_name, id) }
  }
  let on = fn(lookup, change) {
    on_subscription(deps, subscriptions, lookup, event, change)
  }

  case event.kind {
    CheckoutCompleted(paid: False, ..) -> {
      // A delayed payment method: the checkout is done, the money is not.
      // The gateway reports the settlement with another event.
      deps.log_info(
        "checkout completed without a settled payment event_id="
        <> event.gateway_event_id,
      )
      Ok([])
    }
    CheckoutCompleted(
      checkout_session_ref:,
      customer_ref:,
      subscription_ref:,
      paid: True,
    ) ->
      on(
        by_checkout(
          subscriptions,
          gateway_name,
          checkout_session_ref,
          customer_ref,
        ),
        fn(found) { Ok(subscription.activate(found, subscription_ref)) },
      )
    PaymentSucceeded(
      subscription_ref:,
      current_period_start:,
      current_period_end:,
      ..,
    ) ->
      on(by_gateway_subscription(subscription_ref), fn(found) {
        Ok(subscription.confirm_payment(
          found,
          current_period_start,
          current_period_end,
        ))
      })
    PaymentFailed(subscription_ref:, ..) ->
      on(by_gateway_subscription(subscription_ref), fn(found) {
        Ok(subscription.mark_past_due(found))
      })
    SubscriptionUpdated(
      subscription_ref:,
      status:,
      cancel_at_period_end:,
      price_ref:,
    ) ->
      on(by_gateway_subscription(subscription_ref), fn(found) {
        use found <- result.map(sync_plan(
          deps,
          stores.plans,
          gateway_name,
          found,
          price_ref,
        ))
        subscription.sync_from_gateway(
          found,
          option.map(status, mappers.to_subscription_status),
          cancel_at_period_end,
        )
      })
    SubscriptionCanceled(subscription_ref:) ->
      on(by_gateway_subscription(subscription_ref), fn(found) {
        Ok(subscription.cancel(found, timestamp.system_time()))
      })
    Unknown -> {
      // Events with no local meaning are acknowledged so the gateway stops
      // retrying.
      deps.log_info(
        "gateway event with no local effect event_type="
        <> payment_gateway.event_type(event.kind)
        <> " event_id="
        <> event.gateway_event_id,
      )
      Ok([])
    }
  }
}

/// A plan changed at the gateway (in its billing portal) moves the local
/// subscription to the plan of the new price, so the features follow what
/// the customer pays for.
fn sync_plan(
  deps: Deps,
  plans: PlanRepository,
  gateway_name: String,
  found: Subscription,
  price_ref: Option(String),
) -> Result(Subscription, AppError) {
  case present(price_ref) {
    None -> Ok(found)
    Some(price_id) ->
      case plans.get_by_gateway_price_id(gateway_name, price_id) {
        Ok(target) -> Ok(subscription.change_plan(found, plan.id(target)))
        Error(err) ->
          case error.is_not_found(err) {
            False -> Error(err)
            True -> {
              deps.log_warning(
                "gateway price matches no plan subscription_id="
                <> int.to_string(subscription.id(found))
                <> " price_id="
                <> price_id,
              )
              Ok(found)
            }
          }
      }
  }
}

/// The subscription a completed checkout paid for: by the checkout session
/// when the gateway reports it, otherwise (or for subscriptions created before
/// sessions were tracked) by the customer.
fn by_checkout(
  subscriptions: SubscriptionRepository,
  gateway_name: String,
  session_ref: Option(String),
  customer_ref: Option(String),
) -> Lookup {
  let by_customer = {
    use customer_id <- option.map(present(customer_ref))
    fn() {
      subscriptions.get_open_by_gateway_customer_id(gateway_name, customer_id)
    }
  }
  case present(session_ref) {
    None -> by_customer
    Some(session_id) ->
      Some(fn() {
        case
          subscriptions.get_by_checkout_session_id(gateway_name, session_id),
          by_customer
        {
          Error(err), Some(fallback) ->
            case error.is_not_found(err) {
              True -> fallback()
              False -> Error(err)
            }
          found, _ -> found
        }
      })
  }
}

/// Loads the subscription an event refers to, applies the change and saves it.
/// Events about subscriptions this system does not know are acknowledged:
/// retrying would never make them appear.
fn on_subscription(
  deps: Deps,
  subscriptions: SubscriptionRepository,
  lookup: Lookup,
  event: GatewayEvent,
  change: fn(Subscription) -> Result(Subscription, AppError),
) -> Result(List(FollowUp), AppError) {
  case lookup {
    None -> Ok([])
    Some(find) ->
      case find() {
        Ok(found) -> update(deps, subscriptions, found, event, change)
        Error(err) ->
          case error.is_not_found(err) {
            False -> Error(err)
            True -> {
              deps.log_warning(
                "gateway event for a subscription unknown locally",
              )
              Ok([])
            }
          }
      }
  }
}

fn update(
  deps: Deps,
  subscriptions: SubscriptionRepository,
  found: Subscription,
  event: GatewayEvent,
  change: fn(Subscription) -> Result(Subscription, AppError),
) -> Result(List(FollowUp), AppError) {
  let ignore = fn(why) {
    deps.log_info(
      "gateway event ignored ("
      <> why
      <> ") subscription_id="
      <> int.to_string(subscription.id(found))
      <> " event_id="
      <> event.gateway_event_id,
    )
    Ok([])
  }
  use <- bool.lazy_guard(subscription.is_terminal(found), fn() {
    ignore("subscription canceled")
  })
  use <- bool.lazy_guard(subscription.is_stale(found, event.occurred_at), fn() {
    case event.kind {
      // A late invoice still tells which period was paid.
      PaymentSucceeded(current_period_start:, current_period_end:, ..) ->
        subscription.extend_period(
          found,
          current_period_start,
          current_period_end,
        )
        |> subscriptions.save
        |> result.replace([])
      _ -> ignore("older than the last event applied")
    }
  })
  use changed <- result.try(change(found))
  let changed = subscription.record_event(changed, event.occurred_at)
  let newly_entitled =
    subscription.grants_access(subscription.status(changed))
    && !subscription.grants_access(subscription.status(found))
  case newly_entitled {
    False -> subscriptions.save(changed) |> result.replace([])
    True -> entitle(deps, subscriptions, changed)
  }
}

/// A user holds one entitled subscription at a time. When another one is
/// already entitled (two checkouts paid), the newer one is canceled here and at
/// the gateway, and logged so its payment can be refunded.
fn entitle(
  deps: Deps,
  subscriptions: SubscriptionRepository,
  changed: Subscription,
) -> Result(List(FollowUp), AppError) {
  case subscriptions.get_active_by_user_id(subscription.user_id(changed)) {
    Error(err) ->
      case error.is_not_found(err) {
        False -> Error(err)
        True -> subscriptions.save(changed) |> result.replace([])
      }
    Ok(other) -> {
      case subscription.id(other) == subscription.id(changed) {
        True -> subscriptions.save(changed) |> result.replace([])
        False -> {
          deps.log_warning(
            "duplicate paid subscription canceled, refund it manually subscription_id="
            <> int.to_string(subscription.id(changed))
            <> " kept_subscription_id="
            <> int.to_string(subscription.id(other)),
          )
          let canceled = subscription.cancel(changed, timestamp.system_time())
          use _ <- result.map(subscriptions.save(canceled))
          case subscription.gateway_subscription_id(canceled) {
            None -> []
            Some(gateway_subscription_id) -> [
              CancelAtGateway(
                subscription_id: subscription.id(canceled),
                gateway_subscription_id:,
              ),
            ]
          }
        }
      }
    }
  }
}

fn run_follow_up(deps: Deps, follow_up: FollowUp) -> Nil {
  case follow_up {
    CancelAtGateway(subscription_id:, gateway_subscription_id:) ->
      case deps.gateway.cancel_subscription(gateway_subscription_id) {
        Ok(Nil) -> Nil
        Error(reason) ->
          deps.log_warning(
            "failed to cancel duplicate gateway subscription subscription_id="
            <> int.to_string(subscription_id)
            <> " error=\""
            <> reason
            <> "\"",
          )
      }
  }
}

/// Keeps the reason of a failed event for auditing. Best effort: the caller
/// gets the original error.
fn record_failure(
  deps: Deps,
  gateway_name: String,
  gateway_event_id: String,
  cause: AppError,
) -> Nil {
  let recorded = {
    use logged <- result.try(deps.events.get_by_gateway_event_id(
      gateway_name,
      gateway_event_id,
    ))
    deps.events.save(payment_event.mark_failed(logged, cause.message))
  }
  case recorded {
    Ok(Nil) -> Nil
    Error(err) ->
      deps.log_warning(
        "failed to record webhook failure event_id="
        <> gateway_event_id
        <> " error=\""
        <> err.message
        <> "\"",
      )
  }
}

fn present(value: Option(String)) -> Option(String) {
  case value {
    Some("") -> None
    _ -> value
  }
}
