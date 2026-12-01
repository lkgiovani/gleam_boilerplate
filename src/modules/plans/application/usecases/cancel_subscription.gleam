import gleam/int
import gleam/option.{None, Some}
import gleam/result
import gleam/time/timestamp
import modules/plans/application/dto.{type UserSubscriptionInput}
import modules/plans/contract/payment_gateway.{type PaymentGateway}
import modules/plans/domain/subscription
import modules/plans/domain/subscription_repository.{type SubscriptionRepository}
import shared/domain/error.{type AppError}

pub type Deps {
  Deps(
    subscriptions: SubscriptionRepository,
    gateway: PaymentGateway,
    log_warning: fn(String) -> Nil,
  )
}

/// Cancels the user's active subscription at the gateway and locally.
pub fn execute(
  deps: Deps,
  input: UserSubscriptionInput,
) -> Result(Nil, AppError) {
  use active <- result.try(deps.subscriptions.get_active_by_user_id(
    input.user_id,
  ))

  case subscription.gateway_subscription_id(active) {
    None -> Nil
    Some(gateway_subscription_id) ->
      // The gateway may have canceled it already: the local cancellation
      // proceeds anyway.
      case deps.gateway.cancel_subscription(gateway_subscription_id) {
        Ok(Nil) -> Nil
        Error(reason) ->
          deps.log_warning(
            "failed to cancel gateway subscription subscription_id="
            <> int.to_string(subscription.id(active))
            <> " gateway_subscription_id="
            <> gateway_subscription_id
            <> " error=\""
            <> reason
            <> "\"",
          )
      }
  }

  subscription.cancel(active, timestamp.system_time())
  |> deps.subscriptions.save
  |> result.replace(Nil)
}
