import gleam/result
import modules/plans/application/dto.{
  type RefundPaymentInput, type RefundPaymentOutput, RefundPaymentOutput,
}
import modules/plans/contract/payment_gateway.{type PaymentGateway, RefundInput}
import modules/plans/domain/errors
import modules/plans/domain/subscription_repository.{type SubscriptionRepository}
import shared/domain/error.{type AppError}

pub type Deps {
  Deps(subscriptions: SubscriptionRepository, gateway: PaymentGateway)
}

/// Refunds a prior charge of a subscription (administrative).
pub fn execute(
  deps: Deps,
  input: RefundPaymentInput,
) -> Result(RefundPaymentOutput, AppError) {
  use _ <- result.try(deps.subscriptions.get_by_id(input.subscription_id))
  use refund <- result.map(
    deps.gateway.refund_payment(RefundInput(
      charge_id: input.charge_id,
      amount_cents: input.amount_cents,
      reason: input.reason,
    ))
    |> result.map_error(error.with_cause(errors.failed_to_refund_payment(), _)),
  )
  RefundPaymentOutput(refund_id: refund.refund_id, status: refund.status)
}
