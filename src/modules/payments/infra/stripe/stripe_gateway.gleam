//// `PaymentGateway` and `WebhookParser` on top of the Stripe API.

import gleam/bit_array
import gleam/dynamic/decode.{type Decoder}
import gleam/int
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/time/timestamp.{type Timestamp}
import modules/payments/infra/stripe/event_mapper
import modules/payments/infra/stripe/stripe_api.{segment}
import modules/payments/infra/stripe/webhook_signature
import modules/plans/contract/payment_gateway.{
  type PaymentGateway, type StatusSnapshot, type WebhookParser, CheckoutResult,
  PaymentGateway, PortalResult, RefundResult, StatusSnapshot, WebhookParser,
}
import shared/infra/observability/tracing.{StringAttribute}

/// Identifies this adapter in configuration, routes and stored references.
pub const name = "stripe"

pub const signature_header = "Stripe-Signature"

pub type StripeConfig {
  StripeConfig(secret_key: String, webhook_secret: String)
}

pub fn billing(config: StripeConfig) -> PaymentGateway {
  let key = config.secret_key
  PaymentGateway(
    name:,
    create_customer: fn(input) {
      use <- traced("create_customer")
      stripe_api.post_idempotent(
        key,
        "/v1/customers",
        [#("email", input.email), #("name", input.name)],
        input.idempotency_key,
        id_field(),
      )
    },
    create_checkout_session: fn(input) {
      use <- traced("create_checkout_session")
      stripe_api.post_idempotent(
        key,
        "/v1/checkout/sessions",
        [
          #("customer", input.customer_id),
          #("mode", "subscription"),
          #("line_items[0][price]", input.price_id),
          #("line_items[0][quantity]", "1"),
          #("success_url", input.success_url),
          #("cancel_url", input.cancel_url),
        ],
        input.idempotency_key,
        {
          use session_id <- decode.field("id", decode.string)
          use session_url <- nullable_text("url")
          decode.success(CheckoutResult(session_id:, session_url:))
        },
      )
    },
    cancel_subscription: fn(subscription_id) {
      use <- traced("cancel_subscription")
      stripe_api.delete(
        key,
        "/v1/subscriptions/" <> segment(subscription_id),
        decode.success(Nil),
      )
    },
    get_subscription_status: fn(subscription_id) {
      use <- traced("get_subscription_status")
      stripe_api.get(
        key,
        "/v1/subscriptions/" <> segment(subscription_id),
        status_snapshot(),
      )
    },
    // Attaches the payment method to the customer and makes it the default
    // for invoices.
    update_payment_method: fn(input) {
      use <- traced("update_payment_method")
      use _ <- result.try(stripe_api.post(
        key,
        "/v1/payment_methods/" <> segment(input.payment_method_id) <> "/attach",
        [#("customer", input.customer_id)],
        decode.success(Nil),
      ))
      stripe_api.post(
        key,
        "/v1/customers/" <> segment(input.customer_id),
        [#("invoice_settings[default_payment_method]", input.payment_method_id)],
        decode.success(Nil),
      )
    },
    refund_payment: fn(input) {
      use <- traced("refund_payment")
      let form =
        [
          Some(#("charge", input.charge_id)),
          option.map(input.amount_cents, fn(amount) {
            #("amount", int.to_string(amount))
          }),
          option.map(input.reason, fn(reason) { #("reason", reason) }),
        ]
        |> option.values
      stripe_api.post_idempotent(
        key,
        "/v1/refunds",
        form,
        input.idempotency_key,
        {
          use refund_id <- decode.field("id", decode.string)
          use status <- nullable_text("status")
          decode.success(RefundResult(refund_id:, status:))
        },
      )
    },
    get_charge_customer: fn(charge_id) {
      use <- traced("get_charge_customer")
      stripe_api.get(
        key,
        "/v1/charges/" <> segment(charge_id),
        decode.optional_field(
          "customer",
          None,
          decode.optional(decode.string),
          decode.success,
        ),
      )
    },
    create_billing_portal_session: fn(input) {
      use <- traced("create_billing_portal_session")
      stripe_api.post(
        key,
        "/v1/billing_portal/sessions",
        [#("customer", input.customer_id), #("return_url", input.return_url)],
        {
          use url <- decode.field("url", decode.string)
          decode.success(PortalResult(url:))
        },
      )
    },
  )
}

/// Verifies the Stripe-Signature over the raw body, then translates the event.
pub fn webhooks(config: StripeConfig) -> WebhookParser {
  WebhookParser(name:, signature_header:, parse_event: fn(payload, signature) {
    use <- traced("parse_event")
    let #(now, _) =
      timestamp.to_unix_seconds_and_nanoseconds(timestamp.system_time())
    use _ <- result.try(webhook_signature.verify(
      payload,
      signature,
      config.webhook_secret,
      now,
    ))
    use raw <- result.try(
      bit_array.to_string(payload)
      |> result.replace_error("stripe: payload is not UTF-8"),
    )
    event_mapper.map_event(raw)
  })
}

/// A client span per gateway call, failed when the gateway refuses it.
fn traced(
  operation: String,
  call: fn() -> Result(a, String),
) -> Result(a, String) {
  use <- tracing.with_span("stripe." <> operation, tracing.Client, [
    StringAttribute("server.address", "api.stripe.com"),
  ])
  let result = call()
  case result {
    Ok(_) -> Nil
    Error(reason) -> tracing.set_error("gateway_error", reason)
  }
  result
}

fn id_field() -> Decoder(String) {
  decode.field("id", decode.string, decode.success)
}

fn nullable_text(key: String, next: fn(String) -> Decoder(a)) -> Decoder(a) {
  decode.optional_field(key, None, decode.optional(decode.string), fn(value) {
    next(option.unwrap(value, ""))
  })
}

/// Since the "basil" API the billing period lives on the subscription items;
/// older API versions keep it on the subscription.
fn status_snapshot() -> Decoder(StatusSnapshot) {
  use status <- decode.field("status", decode.string)
  use cancel_at_period_end <- decode.optional_field(
    "cancel_at_period_end",
    False,
    decode.bool,
  )
  use item_start <- period("current_period_start", True)
  use item_end <- period("current_period_end", True)
  use own_start <- period("current_period_start", False)
  use own_end <- period("current_period_end", False)
  decode.success(StatusSnapshot(
    status: event_mapper.map_subscription_status(status),
    cancel_at_period_end:,
    current_period_start: option.or(item_start, own_start),
    current_period_end: option.or(item_end, own_end),
  ))
}

fn period(
  key: String,
  on_item: Bool,
  next: fn(Option(Timestamp)) -> Decoder(a),
) -> Decoder(a) {
  let path = case on_item {
    True -> ["items", "data"]
    False -> []
  }
  let seconds = case on_item {
    True ->
      decode.optionally_at(path, [], decode.list(optional_int(key)))
      |> decode.map(fn(items) {
        case items {
          [first, ..] -> first
          [] -> None
        }
      })
    False -> optional_int(key)
  }
  decode.then(seconds, fn(value) {
    next(option.map(value, timestamp.from_unix_seconds))
  })
}

fn optional_int(key: String) -> Decoder(Option(Int)) {
  decode.optionally_at([key], None, decode.optional(decode.int))
}
