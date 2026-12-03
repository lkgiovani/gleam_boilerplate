import gleam/option.{None, Some}
import gleam/time/timestamp
import modules/payments/container as payments
import modules/payments/infra/mock/mock_payment_gateway
import modules/payments/infra/stripe/stripe_gateway.{StripeConfig}
import modules/payments/infra/stripe/webhook_signature
import modules/plans/contract/payment_gateway.{
  CreateCheckoutInput, CreateCustomerInput, RefundInput, SubscriptionCanceled,
}

const stripe_config =
  StripeConfig(secret_key: "", webhook_secret: "whsec_test_secret")

pub fn the_registry_knows_stripe_and_mock_test() {
  assert payments.select("stripe", stripe_config)
    == Ok(payments.Stripe(stripe_config))
  assert payments.select("mock", stripe_config) == Ok(payments.Mock)
}

pub fn an_unknown_gateway_fails_naming_the_registered_ones_test() {
  assert payments.select("paypal", stripe_config)
    == Error(
      "payment gateway \"paypal\" not registered (registered: mock, stripe)",
    )
}

pub fn the_selected_adapter_serves_both_ports_test() {
  let gateway = payments.new(payments.Stripe(stripe_config))
  assert gateway.billing.name == "stripe"
  assert gateway.webhooks.name == "stripe"
  assert gateway.webhooks.signature_header == "Stripe-Signature"

  let mock = payments.new(payments.Mock)
  assert mock.billing.name == "mock"
  assert mock.webhooks.signature_header == "Mock-Signature"
}

pub fn the_stripe_client_refuses_to_call_without_a_key_test() {
  let gateway = stripe_gateway.billing(stripe_config)
  assert gateway.create_customer(CreateCustomerInput(
      email: "a@b.c",
      name: "A",
      idempotency_key: "key-1",
    ))
    == Error("stripe: STRIPE_SECRET_KEY is not configured")
}

fn now() -> Int {
  let #(seconds, _) =
    timestamp.to_unix_seconds_and_nanoseconds(timestamp.system_time())
  seconds
}

pub fn stripe_verifies_the_signature_over_the_raw_body_and_maps_the_event_test() {
  let parser = stripe_gateway.webhooks(stripe_config)
  let payload = <<
    "{\"id\":\"evt_signed\",\"object\":\"event\",\"type\":\"customer.subscription.deleted\",\"data\":{\"object\":{\"id\":\"sub_1\"}}}",
  >>
  let signature =
    webhook_signature.header(payload, stripe_config.webhook_secret, now())

  let assert Ok(event) = parser.parse_event(payload, signature)
  assert event.gateway_event_id == "evt_signed"
  assert event.kind == SubscriptionCanceled(subscription_ref: Some("sub_1"))
}

pub fn stripe_rejects_a_forged_signature_a_tampered_body_and_an_old_event_test() {
  let parser = stripe_gateway.webhooks(stripe_config)
  let payload = <<"{\"id\":\"evt_1\",\"type\":\"invoice.paid\"}">>
  let signature =
    webhook_signature.header(payload, stripe_config.webhook_secret, now())

  let assert Error(_) = parser.parse_event(payload, "t=1,v1=forged")
  let assert Error(_) = parser.parse_event(<<payload:bits, " ">>, signature)
  let assert Error(_) = parser.parse_event(payload, "garbage")

  let old =
    webhook_signature.header(
      payload,
      stripe_config.webhook_secret,
      now() - webhook_signature.tolerance_seconds - 1,
    )
  assert parser.parse_event(payload, old)
    == Error("stripe: timestamp outside the tolerance zone")
}

pub fn the_mock_records_calls_scripts_results_and_rejects_webhooks_until_programmed_test() {
  let mock = mock_payment_gateway.start("mock")
  let billing = mock_payment_gateway.billing(mock)
  let checkout =
    CreateCheckoutInput(
      customer_id: "c",
      price_id: "p",
      success_url: "s",
      cancel_url: "x",
      idempotency_key: "key-2",
    )
  mock_payment_gateway.set_next_checkout_session_id(mock, "cs_custom")

  assert billing.create_customer(CreateCustomerInput(
      email: "a@example.com",
      name: "A",
      idempotency_key: "key-1",
    ))
    == Ok("cus_mock_a@example.com")
  let assert Ok(first) = billing.create_checkout_session(checkout)
  let assert Ok(second) = billing.create_checkout_session(checkout)
  assert first.session_id == "cs_custom"
  assert second.session_id == "cs_mock_session_123"

  let parser = mock_payment_gateway.webhooks(mock)
  assert parser.parse_event(<<"{}">>, "sig")
    == Error("mock: parse_event not stubbed")

  mock_payment_gateway.fail(mock, "refund_payment", "declined")
  assert billing.refund_payment(RefundInput(
      charge_id: "ch_1",
      amount_cents: None,
      reason: None,
      idempotency_key: "key-3",
    ))
    == Error("declined")
}
