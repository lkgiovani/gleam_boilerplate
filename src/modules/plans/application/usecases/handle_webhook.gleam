import gleam/bool
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/time/timestamp
import modules/plans/application/dto.{type HandleWebhookInput}
import modules/plans/application/mappers
import modules/plans/contract/payment_gateway.{
  type GatewayEvent, CheckoutCompleted, PaymentFailed, PaymentSucceeded,
  SubscriptionCanceled, SubscriptionUpdated, Unknown,
}
import modules/plans/domain/errors
import modules/plans/domain/payment_event
import modules/plans/domain/payment_event_repository.{
  type PaymentEventRepository,
}
import modules/plans/domain/subscription.{type Subscription}
import modules/plans/domain/subscription_repository.{type SubscriptionRepository}
import shared/domain/error.{type AppError}

/// The repositories bound to the connection of the webhook transaction.
pub type Stores {
  Stores(subscriptions: SubscriptionRepository, events: PaymentEventRepository)
}

pub type Deps {
  Deps(
    events: PaymentEventRepository,
    /// Runs the work in one transaction: `Ok` commits, `Error` rolls back.
    in_tx: fn(fn(Stores) -> Result(Nil, AppError)) -> Result(Nil, AppError),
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
      use <- bool.guard(logged.processed, Ok(Nil))
      use _ <- result.try(apply(deps, stores.subscriptions, gateway_name, event))
      stores.events.save(payment_event.mark_processed(
        logged,
        timestamp.system_time(),
      ))
    })

  case applied {
    Ok(Nil) -> Ok(Nil)
    Error(err) -> {
      record_failure(deps, gateway_name, event.gateway_event_id, err)
      Error(err)
    }
  }
}

/// Routes the canonical event to the subscription behavior it describes.
fn apply(
  deps: Deps,
  subscriptions: SubscriptionRepository,
  gateway_name: String,
  event: GatewayEvent,
) -> Result(Nil, AppError) {
  let by_gateway_subscription = fn(ref) {
    use id <- option.map(present(ref))
    fn() { subscriptions.get_by_gateway_subscription_id(gateway_name, id) }
  }
  let on = fn(lookup, change) {
    on_subscription(deps, subscriptions, lookup, change)
  }

  case event.kind {
    CheckoutCompleted(checkout_session_ref:, customer_ref:, subscription_ref:) ->
      on(
        by_checkout(
          subscriptions,
          gateway_name,
          checkout_session_ref,
          customer_ref,
        ),
        subscription.activate(_, subscription_ref),
      )
    PaymentSucceeded(
      subscription_ref:,
      current_period_start:,
      current_period_end:,
      ..,
    ) ->
      on(
        by_gateway_subscription(subscription_ref),
        subscription.confirm_payment(
          _,
          current_period_start,
          current_period_end,
        ),
      )
    PaymentFailed(subscription_ref:, ..) ->
      on(by_gateway_subscription(subscription_ref), subscription.mark_past_due)
    SubscriptionUpdated(subscription_ref:, status:, cancel_at_period_end:) ->
      on(
        by_gateway_subscription(subscription_ref),
        subscription.sync_from_gateway(
          _,
          option.map(status, mappers.to_subscription_status),
          cancel_at_period_end,
        ),
      )
    SubscriptionCanceled(subscription_ref:) ->
      on(by_gateway_subscription(subscription_ref), subscription.cancel(
        _,
        timestamp.system_time(),
      ))
    Unknown -> {
      // Events with no local meaning are acknowledged so the gateway stops
      // retrying.
      deps.log_info(
        "gateway event with no local effect event_type="
        <> payment_gateway.event_type(event.kind)
        <> " event_id="
        <> event.gateway_event_id,
      )
      Ok(Nil)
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
  change: fn(Subscription) -> Subscription,
) -> Result(Nil, AppError) {
  case lookup {
    None -> Ok(Nil)
    Some(find) ->
      case find() {
        Ok(found) -> subscriptions.save(change(found)) |> result.replace(Nil)
        Error(err) ->
          case error.is_not_found(err) {
            False -> Error(err)
            True -> {
              deps.log_warning(
                "gateway event for a subscription unknown locally",
              )
              Ok(Nil)
            }
          }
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
