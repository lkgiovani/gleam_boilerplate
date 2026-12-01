import gleam/option.{None, Some}
import gleam/result
import modules/plans/application/dto.{type UpdatePaymentMethodInput}
import modules/plans/contract/payment_gateway.{type PaymentGateway}
import modules/plans/domain/errors
import modules/plans/domain/subscription
import modules/plans/domain/subscription_repository.{type SubscriptionRepository}
import shared/domain/error.{type AppError}

pub type Deps {
  Deps(subscriptions: SubscriptionRepository, gateway: PaymentGateway)
}

/// Replaces the default payment method of the customer behind the user's
/// active subscription.
pub fn execute(
  deps: Deps,
  input: UpdatePaymentMethodInput,
) -> Result(Nil, AppError) {
  use active <- result.try(deps.subscriptions.get_active_by_user_id(
    input.user_id,
  ))
  use customer_id <- result.try(case subscription.gateway_customer_id(active) {
    Some(id) -> Ok(id)
    None -> Error(errors.customer_not_found_in_gateway())
  })

  deps.gateway.update_payment_method(payment_gateway.UpdatePaymentMethodInput(
    customer_id:,
    payment_method_id: input.payment_method_id,
  ))
  |> result.map_error(error.with_cause(
    errors.failed_to_update_payment_method(),
    _,
  ))
}
