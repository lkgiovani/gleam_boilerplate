import gleam/http
import gleam/option.{None, Some}
import modules/payments/infra/mock/mock_payment_gateway
import modules/plans/contract/payment_gateway.{
  type EventKind, CheckoutCompleted, GatewayEvent, PaymentFailed,
  SubscriptionCanceled, SubscriptionUpdated,
}
import modules/plans/domain/plan.{NewPlan}
import modules/plans/domain/subscription
import support/in_memory_plans
import support/table
import support/test_app.{type TestApp, field, send}
import wisp.{type Response}
import wisp/simulate

fn webhook(app: TestApp, gateway: String, body: String, signature: String) {
  let req =
    simulate.request(http.Post, "/api/webhooks/" <> gateway)
    |> simulate.string_body(body)
  case signature {
    "" -> req
    _ -> simulate.header(req, "mock-signature", signature)
  }
  |> send(app, _)
}

fn deliver(app: TestApp, id: String, kind: EventKind) -> Response {
  mock_payment_gateway.set_next_event(
    app.gateway,
    GatewayEvent(
      gateway_event_id: id,
      kind:,
      raw_payload: "{\"id\":\"" <> id <> "\"}",
      occurred_at: None,
    ),
  )
  webhook(app, "stripe", "{\"id\":\"" <> id <> "\"}", "valid")
}

/// A pending checkout (session "cs_1", customer "cus_1") of user 1.
fn pending_checkout(app: TestApp, session: String) -> Nil {
  let assert Ok(new_plan) =
    plan.create(NewPlan(
      name: "Pro",
      slug: "pro-" <> session,
      description: None,
      price_cents: None,
      currency: None,
      billing_interval: "monthly",
      features: None,
      sort_order: None,
      gateway_price_id: Some("price_pro"),
      gateway_name: "stripe",
    ))
  let assert Ok(stored) =
    in_memory_plans.plan_repository(app.plans).add(new_plan)
  let assert Ok(_) =
    in_memory_plans.subscription_repository(app.plans).add(
      subscription.start_checkout(
        user_id: 1,
        plan_id: plan.id(stored),
        gateway_name: "stripe",
        gateway_customer_id: "cus_1",
        checkout_session_id: Some(session),
      ),
    )
  Nil
}

fn subscription_rows(app: TestApp) -> List(subscription.SubscriptionSnapshot) {
  let assert Ok(first) =
    in_memory_plans.subscription_repository(app.plans).get_by_id(1)
  let rest = case
    in_memory_plans.subscription_repository(app.plans).get_by_id(2)
  {
    Ok(second) -> [subscription.snapshot(second)]
    Error(_) -> []
  }
  [subscription.snapshot(first), ..rest]
}

// Authentication of the webhook

pub fn missing_signature_empty_payload_and_invalid_signature_are_bad_requests_test() {
  let app = test_app.new()

  let unsigned = webhook(app, "stripe", "{}", "")
  assert unsigned.status == 400
  assert field(unsigned, "message") == "missing webhook signature header"

  let empty = webhook(app, "stripe", "", "valid")
  assert empty.status == 400
  assert field(empty, "message") == "empty webhook payload"

  // The mock rejects every event until one is programmed.
  let forged = webhook(app, "stripe", "{}", "forged")
  assert forged.status == 400
  assert field(forged, "message") == "invalid webhook signature"
}

pub fn a_gateway_other_than_the_active_one_is_not_registered_test() {
  let response = webhook(test_app.new(), "mercadopago", "{}", "valid")
  assert response.status == 404
  assert field(response, "message")
    == "payment gateway \"mercadopago\" not registered"
}

pub fn the_parser_receives_the_raw_body_byte_for_byte_test() {
  let app = test_app.new()
  mock_payment_gateway.set_next_event(
    app.gateway,
    GatewayEvent(
      gateway_event_id: "evt_raw",
      kind: payment_gateway.Unknown,
      raw_payload: "{}",
      occurred_at: None,
    ),
  )

  let response = webhook(app, "stripe", "{\"id\":\"evt_raw\"}", "valid")

  assert response.status == 200
  assert mock_payment_gateway.calls(app.gateway)
    == [
      mock_payment_gateway.ParseEvent(
        payload: "{\"id\":\"evt_raw\"}",
        signature: "valid",
      ),
    ]
}

// Effects

pub fn checkout_completed_activates_exactly_the_paid_checkout_test() {
  let app = test_app.new()
  pending_checkout(app, "cs_1")
  pending_checkout(app, "cs_2")

  let response =
    deliver(
      app,
      "evt_1",
      CheckoutCompleted(
        checkout_session_ref: Some("cs_2"),
        customer_ref: Some("cus_1"),
        subscription_ref: Some("sub_2"),
        paid: True,
      ),
    )

  assert response.status == 200
  let assert [first, second] = subscription_rows(app)
  assert first.status == subscription.Incomplete
  assert second.status == subscription.Active
  assert second.gateway_subscription_id == Some("sub_2")
}

pub fn invoice_failed_updated_and_canceled_test() {
  let app = test_app.new()
  pending_checkout(app, "cs_1")
  let assert 200 =
    deliver(
      app,
      "evt_1",
      CheckoutCompleted(
        checkout_session_ref: Some("cs_1"),
        customer_ref: None,
        subscription_ref: Some("sub_1"),
        paid: True,
      ),
    ).status

  let assert 200 =
    deliver(
      app,
      "evt_2",
      PaymentFailed(subscription_ref: Some("sub_1"), failure_reason: None),
    ).status
  let assert [failed] = subscription_rows(app)
  assert failed.status == subscription.PastDue

  let assert 200 =
    deliver(
      app,
      "evt_3",
      SubscriptionUpdated(
        subscription_ref: Some("sub_1"),
        status: Some(payment_gateway.Trialing),
        cancel_at_period_end: True,
        price_ref: None,
      ),
    ).status
  let assert [updated] = subscription_rows(app)
  assert updated.status == subscription.Trialing
  assert updated.cancel_at_period_end

  let assert 200 =
    deliver(app, "evt_4", SubscriptionCanceled(subscription_ref: Some("sub_1"))).status
  let assert [canceled] = subscription_rows(app)
  assert canceled.status == subscription.Canceled
}

pub fn a_duplicate_delivery_is_logged_and_applied_once_test() {
  let app = test_app.new()
  pending_checkout(app, "cs_1")
  let completed = fn(sub) {
    CheckoutCompleted(
      checkout_session_ref: Some("cs_1"),
      customer_ref: None,
      subscription_ref: Some(sub),
      paid: True,
    )
  }

  assert deliver(app, "evt_1", completed("sub_1")).status == 200
  assert deliver(app, "evt_1", completed("sub_other")).status == 200

  let assert [active] = subscription_rows(app)
  assert active.gateway_subscription_id == Some("sub_1")
  let assert [logged] = table.values(app.plans.events)
  assert logged.processed
  assert logged.payload == "{\"id\":\"evt_1\"}"
}

pub fn events_about_subscriptions_unknown_locally_are_acknowledged_test() {
  let app = test_app.new()
  let response =
    deliver(
      app,
      "evt_ghost",
      PaymentFailed(subscription_ref: Some("sub_ghost"), failure_reason: None),
    )

  assert response.status == 200
  let assert [logged] = table.values(app.plans.events)
  assert logged.processed
}
