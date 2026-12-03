import gleam/json
import gleam/list
import gleam/option.{None, Some}
import gleam/time/timestamp
import modules/payments/infra/stripe/event_mapper
import modules/plans/contract/payment_gateway.{
  CheckoutCompleted, GatewayEvent, PaymentFailed, PaymentSucceeded,
  SubscriptionCanceled, SubscriptionUpdated, Unknown,
}

fn stripe_event(
  event_type: String,
  object: List(#(String, json.Json)),
) -> String {
  json.object([
    #("id", json.string("evt_123")),
    #("object", json.string("event")),
    #("type", json.string(event_type)),
    #("data", json.object([#("object", json.object(object))])),
  ])
  |> json.to_string
}

pub fn every_stripe_type_maps_to_a_canonical_kind_test() {
  let kinds =
    [
      "checkout.session.completed", "invoice.paid", "invoice.payment_failed",
      "customer.subscription.updated", "customer.subscription.deleted",
      "some.unhandled.event",
    ]
    |> list.map(fn(event_type) {
      let raw = stripe_event(event_type, [])
      let assert Ok(GatewayEvent(
        gateway_event_id: "evt_123",
        kind:,
        raw_payload:,
        occurred_at: _,
      )) = event_mapper.map_event(raw)
      assert raw_payload == raw
      payment_gateway.event_type(kind)
    })
  assert kinds
    == [
      "checkout_completed", "payment_succeeded", "payment_failed",
      "subscription_updated", "subscription_canceled", "unknown",
    ]
}

pub fn checkout_completed_carries_the_session_customer_and_subscription_test() {
  let assert Ok(event) =
    event_mapper.map_event(
      stripe_event("checkout.session.completed", [
        #("id", json.string("cs_1")),
        #("customer", json.string("cus_1")),
        #("subscription", json.string("sub_1")),
        #("payment_status", json.string("paid")),
      ]),
    )
  assert event.kind
    == CheckoutCompleted(
      checkout_session_ref: Some("cs_1"),
      customer_ref: Some("cus_1"),
      subscription_ref: Some("sub_1"),
      paid: True,
    )
}

pub fn a_checkout_is_paid_only_when_stripe_says_so_test() {
  let paid = fn(event_type, fields) {
    let assert Ok(event) =
      event_mapper.map_event(stripe_event(event_type, fields))
    let assert CheckoutCompleted(paid:, ..) = event.kind
    paid
  }
  assert !paid("checkout.session.completed", [])
  assert !paid("checkout.session.completed", [
    #("payment_status", json.string("unpaid")),
  ])
  assert paid("checkout.session.completed", [
    #("payment_status", json.string("no_payment_required")),
  ])
  assert paid("checkout.session.async_payment_succeeded", [
    #("payment_status", json.string("paid")),
  ])
}

pub fn events_carry_when_they_happened_test() {
  let assert Ok(event) =
    event_mapper.map_event(
      "{\"id\":\"evt_1\",\"type\":\"invoice.paid\",\"created\":1767225600,\"data\":{\"object\":{}}}",
    )
  assert event.occurred_at == Some(timestamp.from_unix_seconds(1_767_225_600))
}

pub fn subscription_updated_carries_the_price_of_the_first_item_test() {
  let assert Ok(event) =
    event_mapper.map_event(
      stripe_event("customer.subscription.updated", [
        #("id", json.string("sub_1")),
        #(
          "items",
          json.object([
            #(
              "data",
              json.preprocessed_array([
                json.object([
                  #("price", json.object([#("id", json.string("price_basic"))])),
                ]),
              ]),
            ),
          ]),
        ),
      ]),
    )
  let assert SubscriptionUpdated(price_ref:, ..) = event.kind
  assert price_ref == Some("price_basic")
}

pub fn invoice_paid_reads_the_subscription_at_the_top_or_under_parent_test() {
  let assert Ok(legacy) =
    event_mapper.map_event(
      stripe_event("invoice.paid", [
        #("subscription", json.string("sub_1")),
        #("period_start", json.int(1_767_225_600)),
        #("period_end", json.int(1_769_904_000)),
        #("amount_paid", json.int(2990)),
        #("currency", json.string("brl")),
      ]),
    )
  assert legacy.kind
    == PaymentSucceeded(
      subscription_ref: Some("sub_1"),
      current_period_start: Some(timestamp.from_unix_seconds(1_767_225_600)),
      current_period_end: Some(timestamp.from_unix_seconds(1_769_904_000)),
      amount_cents: Some(2990),
      currency: Some("brl"),
    )

  let assert Ok(basil) =
    event_mapper.map_event(
      stripe_event("invoice.paid", [
        #(
          "parent",
          json.object([
            #(
              "subscription_details",
              json.object([#("subscription", json.string("sub_2"))]),
            ),
          ]),
        ),
      ]),
    )
  let assert PaymentSucceeded(subscription_ref: Some("sub_2"), ..) = basil.kind
}

pub fn payment_failed_carries_the_failure_reason_test() {
  let assert Ok(event) =
    event_mapper.map_event(
      stripe_event("invoice.payment_failed", [
        #("subscription", json.string("sub_1")),
        #(
          "last_finalization_error",
          json.object([#("message", json.string("declined"))]),
        ),
      ]),
    )
  assert event.kind
    == PaymentFailed(
      subscription_ref: Some("sub_1"),
      failure_reason: Some("declined"),
    )
}

pub fn subscription_updated_carries_the_status_in_local_terms_test() {
  let assert Ok(event) =
    event_mapper.map_event(
      stripe_event("customer.subscription.updated", [
        #("id", json.string("sub_1")),
        #("status", json.string("unpaid")),
        #("cancel_at_period_end", json.bool(True)),
      ]),
    )
  assert event.kind
    == SubscriptionUpdated(
      subscription_ref: Some("sub_1"),
      status: Some(payment_gateway.PastDue),
      cancel_at_period_end: True,
      price_ref: None,
    )

  let assert Ok(deleted) =
    event_mapper.map_event(
      stripe_event("customer.subscription.deleted", [
        #("id", json.string("sub_1")),
      ]),
    )
  assert deleted.kind == SubscriptionCanceled(subscription_ref: Some("sub_1"))
}

pub fn a_malformed_object_does_not_break_the_mapper_test() {
  let assert Ok(garbage) =
    event_mapper.map_event(
      "{\"id\":\"evt_1\",\"type\":\"invoice.paid\",\"data\":{\"object\":\"garbage\"}}",
    )
  let assert PaymentSucceeded(subscription_ref: None, ..) = garbage.kind

  let assert Ok(no_data) =
    event_mapper.map_event("{\"id\":\"evt_2\",\"type\":\"invoice.paid\"}")
  let assert PaymentSucceeded(..) = no_data.kind

  let assert Ok(no_type) = event_mapper.map_event("{\"id\":\"evt_3\"}")
  assert no_type.kind == Unknown

  let assert Error(_) = event_mapper.map_event("not json")
}

pub fn stripe_statuses_map_to_local_ones_test() {
  let mapped =
    [
      "active", "trialing", "past_due", "unpaid", "paused", "canceled",
      "incomplete", "incomplete_expired", "something_new",
    ]
    |> list.map(event_mapper.map_subscription_status)
  assert mapped
    == [
      Some(payment_gateway.Active),
      Some(payment_gateway.Trialing),
      Some(payment_gateway.PastDue),
      Some(payment_gateway.PastDue),
      Some(payment_gateway.PastDue),
      Some(payment_gateway.Canceled),
      Some(payment_gateway.Incomplete),
      Some(payment_gateway.Expired),
      None,
    ]
}
