//// Translates Stripe events into the canonical `GatewayEvent`, so nothing
//// Stripe-specific crosses the adapter. The event object is read defensively:
//// a field with an unexpected shape reads as absent.

import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode
import gleam/json
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/time/timestamp.{type Timestamp}
import modules/plans/contract/payment_gateway.{
  type EventKind, type GatewayEvent, type GatewayStatus, CheckoutCompleted,
  GatewayEvent, PaymentFailed, PaymentSucceeded, SubscriptionCanceled,
  SubscriptionUpdated, Unknown,
}

/// Parses the (already verified) body of a Stripe webhook.
pub fn map_event(raw: String) -> Result(GatewayEvent, String) {
  let envelope = {
    use id <- decode.optional_field("id", "", decode.string)
    use event_type <- decode.optional_field("type", "", decode.string)
    use created <- decode.optional_field(
      "created",
      None,
      decode.optional(decode.int),
    )
    use object <- decode.then(decode.optionally_at(
      ["data", "object"],
      dynamic.nil(),
      decode.dynamic,
    ))
    decode.success(#(id, event_type, created, object))
  }
  use #(id, event_type, created, object) <- result.map(
    json.parse(raw, envelope)
    |> result.replace_error("stripe: invalid event payload"),
  )
  GatewayEvent(
    gateway_event_id: id,
    kind: kind(event_type, object),
    raw_payload: raw,
    occurred_at: option.map(created, timestamp.from_unix_seconds),
  )
}

/// Translates Stripe's subscription vocabulary into the local one. Statuses
/// with no local meaning map to `None` (the local status is left untouched).
pub fn map_subscription_status(stripe_status: String) -> Option(GatewayStatus) {
  case stripe_status {
    "active" -> Some(payment_gateway.Active)
    "trialing" -> Some(payment_gateway.Trialing)
    // Payment is owed or missing: the user is not entitled until it is settled.
    "past_due" | "unpaid" | "paused" -> Some(payment_gateway.PastDue)
    "canceled" -> Some(payment_gateway.Canceled)
    "incomplete" -> Some(payment_gateway.Incomplete)
    "incomplete_expired" -> Some(payment_gateway.Expired)
    _ -> None
  }
}

fn kind(event_type: String, object: Dynamic) -> EventKind {
  case event_type {
    // A session paid by a delayed method completes with payment_status
    // "unpaid"; "async_payment_succeeded" follows when the money arrives.
    "checkout.session.completed" ->
      checkout(object, case text(object, ["payment_status"]) {
        Some("paid") | Some("no_payment_required") -> True
        _ -> False
      })
    "checkout.session.async_payment_succeeded" -> checkout(object, True)
    "invoice.paid" ->
      PaymentSucceeded(
        subscription_ref: invoice_subscription(object),
        current_period_start: unix_time(object, "period_start"),
        current_period_end: unix_time(object, "period_end"),
        amount_cents: read(object, ["amount_paid"], decode.int),
        currency: text(object, ["currency"]),
      )
    "invoice.payment_failed" ->
      PaymentFailed(
        subscription_ref: invoice_subscription(object),
        failure_reason: text(object, ["last_finalization_error", "message"]),
      )
    "customer.subscription.updated" ->
      SubscriptionUpdated(
        subscription_ref: text(object, ["id"]),
        status: option.then(text(object, ["status"]), map_subscription_status),
        cancel_at_period_end: read(
          object,
          ["cancel_at_period_end"],
          decode.bool,
        )
          == Some(True),
        price_ref: subscription_price(object),
      )
    "customer.subscription.deleted" ->
      SubscriptionCanceled(subscription_ref: text(object, ["id"]))
    _ -> Unknown
  }
}

fn checkout(session: Dynamic, paid: Bool) -> EventKind {
  CheckoutCompleted(
    checkout_session_ref: text(session, ["id"]),
    customer_ref: text(session, ["customer"]),
    subscription_ref: text(session, ["subscription"]),
    paid:,
  )
}

/// The price of the first item: the plan the subscription bills now.
fn subscription_price(subscription: Dynamic) -> Option(String) {
  let first_price =
    decode.at(["items", "data"], decode.list(decode.dynamic))
    |> decode.map(fn(items) {
      case items {
        [first, ..] -> text(first, ["price", "id"])
        [] -> None
      }
    })
  decode.run(subscription, first_price) |> result.unwrap(None)
}

/// The subscription an invoice belongs to. Since the 2025 "basil" API it lives
/// under `parent.subscription_details`; older API versions keep it at the top.
fn invoice_subscription(invoice: Dynamic) -> Option(String) {
  text(invoice, ["subscription"])
  |> option.lazy_or(fn() {
    text(invoice, ["parent", "subscription_details", "subscription"])
  })
}

fn text(object: Dynamic, path: List(String)) -> Option(String) {
  case read(object, path, decode.string) {
    Some("") -> None
    value -> value
  }
}

fn unix_time(object: Dynamic, key: String) -> Option(Timestamp) {
  read(object, [key], decode.int) |> option.map(timestamp.from_unix_seconds)
}

fn read(
  object: Dynamic,
  path: List(String),
  decoder: decode.Decoder(a),
) -> Option(a) {
  decode.run(object, decode.at(path, decoder)) |> option.from_result
}
