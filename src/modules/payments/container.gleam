//// payments has no domain of its own: it provides the adapters of the ports
//// declared by plans (plans/contract/payment_gateway.gleam), selected by
//// PAYMENT_GATEWAY. Adding a gateway = one variant in `Config`, one branch in
//// `select` and `new`, and a new infra folder.

import modules/payments/infra/mock/mock_payment_gateway
import modules/payments/infra/stripe/stripe_gateway.{type StripeConfig}
import modules/plans/contract/payment_gateway.{
  type PaymentGateway, type WebhookParser,
}

/// The adapter to build, already validated.
pub type Config {
  Stripe(StripeConfig)
  /// No credentials needed: for local development. It accepts no webhook.
  Mock
}

/// What every adapter provides: the billing operations and the webhook parser
/// of one gateway.
pub type Gateway {
  Gateway(billing: PaymentGateway, webhooks: WebhookParser)
}

/// Picks the adapter named by PAYMENT_GATEWAY. Unknown names fail, listing the
/// registered ones, so the app refuses to start.
pub fn select(name: String, stripe: StripeConfig) -> Result(Config, String) {
  case name {
    "stripe" -> Ok(Stripe(stripe))
    "mock" -> Ok(Mock)
    _ ->
      Error(
        "payment gateway \""
        <> name
        <> "\" not registered (registered: mock, stripe)",
      )
  }
}

/// Builds only the selected adapter.
pub fn new(config: Config) -> Gateway {
  case config {
    Stripe(stripe) ->
      Gateway(
        billing: stripe_gateway.billing(stripe),
        webhooks: stripe_gateway.webhooks(stripe),
      )
    Mock -> {
      let mock = mock_payment_gateway.start(mock_payment_gateway.name)
      Gateway(
        billing: mock_payment_gateway.billing(mock),
        webhooks: mock_payment_gateway.webhooks(mock),
      )
    }
  }
}
