import gleam/bool
import gleam/option.{None, Some}
import gleam/result
import modules/plans/application/dto.{
  type CreateBillingPortalInput, type CreateBillingPortalOutput,
  CreateBillingPortalOutput,
}
import modules/plans/contract/payment_gateway.{
  type PaymentGateway, CreatePortalInput,
}
import modules/plans/domain/errors
import modules/plans/domain/subscription
import modules/plans/domain/subscription_repository.{type SubscriptionRepository}
import shared/domain/error.{type AppError}

pub type Deps {
  Deps(
    subscriptions: SubscriptionRepository,
    gateway: PaymentGateway,
    /// Whether the gateway may send the user back to this URL.
    is_allowed_return_url: fn(String) -> Bool,
  )
}

/// Opens a gateway-hosted billing portal session for the customer of the
/// user's active subscription. The portal sends the user back only to an
/// allowed origin.
pub fn execute(
  deps: Deps,
  input: CreateBillingPortalInput,
) -> Result(CreateBillingPortalOutput, AppError) {
  use <- bool.guard(
    !deps.is_allowed_return_url(input.return_url),
    Error(errors.return_url_not_allowed()),
  )
  use active <- result.try(deps.subscriptions.get_active_by_user_id(
    input.user_id,
  ))
  use customer_id <- result.try(case subscription.gateway_customer_id(active) {
    Some(id) -> Ok(id)
    None -> Error(errors.customer_not_found_in_gateway())
  })
  use session <- result.map(
    deps.gateway.create_billing_portal_session(CreatePortalInput(
      customer_id:,
      return_url: input.return_url,
    ))
    |> result.map_error(error.with_cause(
      errors.failed_to_create_portal_session(),
      _,
    )),
  )
  CreateBillingPortalOutput(url: session.url)
}
