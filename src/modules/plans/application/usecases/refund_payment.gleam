import gleam/int
import gleam/option.{None, Some}
import gleam/result
import modules/plans/application/dto.{
  type RefundPaymentInput, type RefundPaymentOutput, RefundPaymentOutput,
}
import modules/plans/contract/payment_gateway.{type PaymentGateway, RefundInput}
import modules/plans/domain/errors
import modules/plans/domain/subscription
import modules/plans/domain/subscription_repository.{type SubscriptionRepository}
import shared/domain/error.{type AppError}

pub type Deps {
  Deps(subscriptions: SubscriptionRepository, gateway: PaymentGateway)
}

/// Refunds a prior charge of a subscription (administrative). The charge
/// must have been billed to the customer of that subscription: the route
/// names a subscription, so it refunds nothing else. The idempotency key is
/// the refund itself, so a repeated request does not refund twice.
pub fn execute(
  deps: Deps,
  input: RefundPaymentInput,
) -> Result(RefundPaymentOutput, AppError) {
  use found <- result.try(deps.subscriptions.get_by_id(input.subscription_id))
  use customer_id <- result.try(case subscription.gateway_customer_id(found) {
    Some(id) -> Ok(id)
    None -> Error(errors.customer_not_found_in_gateway())
  })
  use charge_customer <- result.try(
    deps.gateway.get_charge_customer(input.charge_id)
    |> result.map_error(error.with_cause(errors.failed_to_refund_payment(), _)),
  )
  use _ <- result.try(case charge_customer == Some(customer_id) {
    True -> Ok(Nil)
    False -> Error(errors.charge_not_in_subscription())
  })
  use refund <- result.map(
    deps.gateway.refund_payment(RefundInput(
      charge_id: input.charge_id,
      amount_cents: input.amount_cents,
      reason: input.reason,
      idempotency_key: "refund-"
        <> int.to_string(input.subscription_id)
        <> "-"
        <> input.charge_id
        <> "-"
        <> case input.amount_cents {
        Some(amount) -> int.to_string(amount)
        None -> "full"
      },
    ))
    |> result.map_error(error.with_cause(errors.failed_to_refund_payment(), _)),
  )
  RefundPaymentOutput(refund_id: refund.refund_id, status: refund.status)
}
