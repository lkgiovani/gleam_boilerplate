import gleam/bit_array
import gleam/bool
import gleam/crypto
import gleam/int
import gleam/option.{Some}
import gleam/result
import modules/plans/application/dto.{
  type SubscribeInput, type SubscribeOutput, SubscribeOutput,
}
import modules/plans/contract/payment_gateway.{
  type PaymentGateway, CreateCheckoutInput, CreateCustomerInput,
}
import modules/plans/domain/billing_customer.{BillingCustomer}
import modules/plans/domain/billing_customer_repository.{
  type BillingCustomerRepository,
}
import modules/plans/domain/errors
import modules/plans/domain/plan
import modules/plans/domain/plan_repository.{type PlanRepository}
import modules/plans/domain/subscription
import modules/plans/domain/subscription_repository.{type SubscriptionRepository}
import modules/users/contract/accounts.{type Accounts}
import shared/domain/error.{type AppError}

pub type Deps {
  Deps(
    plans: PlanRepository,
    subscriptions: SubscriptionRepository,
    customers: BillingCustomerRepository,
    accounts: Accounts,
    gateway: PaymentGateway,
    /// Whether the gateway may send the user back to this URL.
    is_allowed_return_url: fn(String) -> Bool,
  )
}

/// Starts a checkout at the payment gateway and records the pending
/// subscription. The gateway customer of a user is created once and reused
/// afterwards. Only an active plan can be bought, and the gateway sends the
/// user back only to the allowed origins, never to a site of the caller's
/// choosing.
pub fn execute(
  deps: Deps,
  input: SubscribeInput,
) -> Result(SubscribeOutput, AppError) {
  use <- bool.guard(
    !deps.is_allowed_return_url(input.success_url)
      || !deps.is_allowed_return_url(input.cancel_url),
    Error(errors.return_url_not_allowed()),
  )
  use _ <- result.try(ensure_not_entitled(deps, input.user_id))
  use found <- result.try(deps.plans.get_by_slug(input.plan_slug))
  use <- bool.guard(!plan.is_active(found), Error(errors.plan_not_found()))
  use price_id <- result.try(plan.checkout_price_id(found))
  use customer_id <- result.try(gateway_customer(deps, input.user_id))

  // Gateway calls stay outside any database transaction.
  use session <- result.try(
    deps.gateway.create_checkout_session(CreateCheckoutInput(
      customer_id:,
      price_id:,
      success_url: input.success_url,
      cancel_url: input.cancel_url,
      idempotency_key: "checkout-"
        <> int.to_string(input.user_id)
        <> "-"
        <> random_key(),
    ))
    |> result.map_error(error.with_cause(errors.failed_to_create_checkout(), _)),
  )

  let pending =
    subscription.start_checkout(
      user_id: input.user_id,
      plan_id: plan.id(found),
      gateway_name: deps.gateway.name,
      gateway_customer_id: customer_id,
      checkout_session_id: Some(session.session_id),
    )
  use _ <- result.map(
    deps.subscriptions.add(pending)
    |> result.map_error(fn(err) {
      error.with_cause(errors.failed_to_create_subscription(), err.message)
    }),
  )

  SubscribeOutput(
    session_id: session.session_id,
    session_url: session.session_url,
  )
}

/// A user holds at most one subscription that grants access.
fn ensure_not_entitled(deps: Deps, user_id: Int) -> Result(Nil, AppError) {
  case deps.subscriptions.get_active_by_user_id(user_id) {
    Ok(_) -> Error(errors.already_subscribed())
    Error(err) ->
      case error.is_not_found(err) {
        True -> Ok(Nil)
        False -> Error(err)
      }
  }
}

/// The user's customer at the active gateway, created on the first checkout.
/// The key is the user: a retried creation returns the customer the first one
/// made.
fn gateway_customer(deps: Deps, user_id: Int) -> Result(String, AppError) {
  case deps.customers.find(user_id, deps.gateway.name) {
    Ok(customer) -> Ok(customer.gateway_customer_id)
    Error(err) ->
      case error.is_not_found(err) {
        False -> Error(err)
        True -> {
          use account <- result.try(deps.accounts.get(user_id))
          use customer_id <- result.try(
            deps.gateway.create_customer(CreateCustomerInput(
              email: account.email,
              name: account.name,
              idempotency_key: "customer-" <> int.to_string(user_id),
            ))
            |> result.map_error(error.with_cause(
              errors.failed_to_create_customer(),
              _,
            )),
          )
          use _ <- result.map(
            deps.customers.add(BillingCustomer(
              user_id:,
              gateway_name: deps.gateway.name,
              gateway_customer_id: customer_id,
            )),
          )
          customer_id
        }
      }
  }
}

fn random_key() -> String {
  crypto.strong_random_bytes(16) |> bit_array.base16_encode
}
