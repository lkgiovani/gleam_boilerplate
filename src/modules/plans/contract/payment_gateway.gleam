//// The ports through which the plans module talks to a payment gateway. They
//// are implemented by modules/payments, which reaches plans only through this
//// contract. Nothing here uses a gateway's own vocabulary: each adapter
//// translates into these types.

import gleam/option.{type Option}
import gleam/time/timestamp.{type Timestamp}

/// A subscription status in local terms, as an adapter reports it.
pub type GatewayStatus {
  Active
  Trialing
  PastDue
  Canceled
  Incomplete
  Expired
}

/// What a webhook event says happened, with the references each case carries.
/// Every reference is `None` when the gateway did not send it.
pub type EventKind {
  CheckoutCompleted(
    checkout_session_ref: Option(String),
    customer_ref: Option(String),
    subscription_ref: Option(String),
    /// Whether the payment is settled. A checkout paid with a delayed method
    /// completes unpaid: it grants nothing until the payment settles.
    paid: Bool,
  )
  PaymentSucceeded(
    subscription_ref: Option(String),
    current_period_start: Option(Timestamp),
    current_period_end: Option(Timestamp),
    amount_cents: Option(Int),
    currency: Option(String),
  )
  PaymentFailed(
    subscription_ref: Option(String),
    failure_reason: Option(String),
  )
  SubscriptionUpdated(
    subscription_ref: Option(String),
    /// `None` when the gateway reported no status or one with no local
    /// meaning.
    status: Option(GatewayStatus),
    cancel_at_period_end: Bool,
    /// The gateway price the subscription bills now: a plan change made at
    /// the gateway (billing portal) moves the local subscription to the plan
    /// of that price.
    price_ref: Option(String),
  )
  SubscriptionCanceled(subscription_ref: Option(String))
  /// An event with no local meaning: acknowledged and ignored.
  Unknown
}

/// A webhook event after the adapter verified and translated it.
pub type GatewayEvent {
  GatewayEvent(
    gateway_event_id: String,
    kind: EventKind,
    /// The body as the gateway sent it (JSON), kept for auditing.
    raw_payload: String,
    /// When the gateway created the event. Gateways do not deliver in order:
    /// an event older than the last one applied to a subscription changes
    /// nothing.
    occurred_at: Option(Timestamp),
  )
}

/// The canonical name of an event kind, stored in the event log.
pub fn event_type(kind: EventKind) -> String {
  case kind {
    CheckoutCompleted(..) -> "checkout_completed"
    PaymentSucceeded(..) -> "payment_succeeded"
    PaymentFailed(..) -> "payment_failed"
    SubscriptionUpdated(..) -> "subscription_updated"
    SubscriptionCanceled(..) -> "subscription_canceled"
    Unknown -> "unknown"
  }
}

// The inputs of the operations that create something at the gateway carry an
// idempotency key: the gateway performs a request with a key it already saw
// only once, so a repeated request cannot charge, refund or create twice.

pub type CreateCustomerInput {
  CreateCustomerInput(email: String, name: String, idempotency_key: String)
}

pub type CreateCheckoutInput {
  CreateCheckoutInput(
    customer_id: String,
    price_id: String,
    success_url: String,
    cancel_url: String,
    idempotency_key: String,
  )
}

pub type CheckoutResult {
  CheckoutResult(session_id: String, session_url: String)
}

/// Replaces the default payment method of a customer.
pub type UpdatePaymentMethodInput {
  UpdatePaymentMethodInput(customer_id: String, payment_method_id: String)
}

/// A refund on a prior charge; without `amount_cents` the whole charge is
/// refunded.
pub type RefundInput {
  RefundInput(
    charge_id: String,
    amount_cents: Option(Int),
    reason: Option(String),
    idempotency_key: String,
  )
}

pub type RefundResult {
  RefundResult(refund_id: String, status: String)
}

/// A session of the gateway-hosted billing portal.
pub type CreatePortalInput {
  CreatePortalInput(customer_id: String, return_url: String)
}

pub type PortalResult {
  PortalResult(url: String)
}

/// The state of a subscription as the gateway sees it right now.
pub type StatusSnapshot {
  StatusSnapshot(
    status: Option(GatewayStatus),
    current_period_start: Option(Timestamp),
    current_period_end: Option(Timestamp),
    cancel_at_period_end: Bool,
  )
}

/// The billing operations the use cases need. Each one fails with the
/// gateway's reason, which the use case keeps as the cause of its own error.
pub type PaymentGateway {
  PaymentGateway(
    /// Identifies the gateway (e.g. "stripe"); it scopes every reference
    /// stored locally.
    name: String,
    /// Returns the gateway customer id.
    create_customer: fn(CreateCustomerInput) -> Result(String, String),
    create_checkout_session: fn(CreateCheckoutInput) ->
      Result(CheckoutResult, String),
    cancel_subscription: fn(String) -> Result(Nil, String),
    get_subscription_status: fn(String) -> Result(StatusSnapshot, String),
    update_payment_method: fn(UpdatePaymentMethodInput) -> Result(Nil, String),
    refund_payment: fn(RefundInput) -> Result(RefundResult, String),
    /// The customer a charge was billed to (`None` when it has none).
    get_charge_customer: fn(String) -> Result(Option(String), String),
    create_billing_portal_session: fn(CreatePortalInput) ->
      Result(PortalResult, String),
  )
}

/// Authenticates and translates an incoming webhook.
pub type WebhookParser {
  WebhookParser(
    name: String,
    /// The request header that carries the signature.
    signature_header: String,
    /// Verifies the signature over the raw body (payload, signature) and
    /// returns the canonical event. Fails when it does not match.
    parse_event: fn(BitArray, String) -> Result(GatewayEvent, String),
  )
}
