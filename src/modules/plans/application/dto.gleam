import gleam/option.{type Option}
import gleam/time/timestamp.{type Timestamp}
import modules/plans/contract/payment_gateway.{type GatewayEvent}
import modules/plans/domain/plan.{
  type FeatureValue, type PlanChanges, type PlanSnapshot,
}
import modules/plans/domain/subscription.{type SubscriptionStatus}

// Plans

/// The response model of a plan.
pub type PlanOutput =
  PlanSnapshot

pub type CreatePlanInput {
  CreatePlanInput(
    name: String,
    slug: String,
    description: Option(String),
    price_cents: Option(Int),
    currency: Option(String),
    billing_interval: String,
    /// Must be a JSON object; validated by the domain.
    features: Option(FeatureValue),
    sort_order: Option(Int),
    gateway_price_id: Option(String),
  )
}

/// Identifies a plan and the fields to change (`None` = keep).
pub type UpdatePlanInput {
  UpdatePlanInput(plan_id: Int, changes: PlanChanges)
}

pub type DeletePlanInput {
  DeletePlanInput(plan_id: Int)
}

pub type GetPlanInput {
  GetPlanInput(slug: String)
}

// Subscriptions

/// The response model of a subscription, with its plan when loaded.
pub type SubscriptionOutput {
  SubscriptionOutput(
    id: Int,
    user_id: Int,
    plan_id: Int,
    status: SubscriptionStatus,
    gateway_subscription_id: Option(String),
    gateway_customer_id: Option(String),
    gateway_name: String,
    current_period_start: Option(Timestamp),
    current_period_end: Option(Timestamp),
    cancel_at_period_end: Bool,
    canceled_at: Option(Timestamp),
    trial_end: Option(Timestamp),
    created_at: Timestamp,
    updated_at: Option(Timestamp),
    plan: Option(PlanOutput),
  )
}

/// Starts a checkout.
pub type SubscribeInput {
  SubscribeInput(
    user_id: Int,
    plan_slug: String,
    success_url: String,
    cancel_url: String,
  )
}

/// The gateway checkout session the client must open.
pub type SubscribeOutput {
  SubscribeOutput(session_id: String, session_url: String)
}

/// Identifies the user whose active subscription is the target.
pub type UserSubscriptionInput {
  UserSubscriptionInput(user_id: Int)
}

/// The live state of the subscription at the gateway. `status` is empty when
/// the gateway reported none.
pub type SubscriptionStatusOutput {
  SubscriptionStatusOutput(
    status: String,
    current_period_start: Option(Timestamp),
    current_period_end: Option(Timestamp),
    cancel_at_period_end: Bool,
  )
}

pub type UpdatePaymentMethodInput {
  UpdatePaymentMethodInput(user_id: Int, payment_method_id: String)
}

pub type CreateBillingPortalInput {
  CreateBillingPortalInput(user_id: Int, return_url: String)
}

pub type CreateBillingPortalOutput {
  CreateBillingPortalOutput(url: String)
}

pub type RefundPaymentInput {
  RefundPaymentInput(
    subscription_id: Int,
    charge_id: String,
    amount_cents: Option(Int),
    reason: Option(String),
  )
}

pub type RefundPaymentOutput {
  RefundPaymentOutput(refund_id: String, status: String)
}

/// Whether a user may use a feature.
pub type CheckFeatureAccessInput {
  CheckFeatureAccessInput(user_id: Int, feature: String)
}

/// The subscription that grants the feature.
pub type CheckFeatureAccessOutput {
  CheckFeatureAccessOutput(subscription_id: Int, plan_slug: String)
}

/// An already authenticated, canonical gateway event.
pub type HandleWebhookInput {
  HandleWebhookInput(gateway_name: String, event: GatewayEvent)
}
