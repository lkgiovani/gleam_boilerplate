import gleam/option.{None, Some}
import gleam/result
import modules/plans/application/dto.{
  type SubscriptionStatusOutput, type UserSubscriptionInput,
  SubscriptionStatusOutput,
}
import modules/plans/application/mappers
import modules/plans/contract/payment_gateway.{type PaymentGateway}
import modules/plans/domain/errors
import modules/plans/domain/subscription
import modules/plans/domain/subscription_repository.{type SubscriptionRepository}
import shared/domain/error.{type AppError}

pub type Deps {
  Deps(subscriptions: SubscriptionRepository, gateway: PaymentGateway)
}

/// Asks the gateway for the live state of the user's active subscription.
pub fn execute(
  deps: Deps,
  input: UserSubscriptionInput,
) -> Result(SubscriptionStatusOutput, AppError) {
  use active <- result.try(deps.subscriptions.get_active_by_user_id(
    input.user_id,
  ))
  use gateway_subscription_id <- result.try(
    case subscription.gateway_subscription_id(active) {
      Some(id) -> Ok(id)
      None -> Error(errors.subscription_not_found())
    },
  )
  use snapshot <- result.map(
    deps.gateway.get_subscription_status(gateway_subscription_id)
    |> result.map_error(error.with_cause(
      errors.failed_to_fetch_subscription_status(),
      _,
    )),
  )

  SubscriptionStatusOutput(
    status: case snapshot.status {
      Some(status) ->
        subscription.status_to_string(mappers.to_subscription_status(status))
      None -> ""
    },
    current_period_start: snapshot.current_period_start,
    current_period_end: snapshot.current_period_end,
    cancel_at_period_end: snapshot.cancel_at_period_end,
  )
}
