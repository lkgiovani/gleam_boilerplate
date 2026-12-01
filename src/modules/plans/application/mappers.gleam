import gleam/option.{type Option}
import modules/plans/application/dto.{
  type PlanOutput, type SubscriptionOutput, SubscriptionOutput,
}
import modules/plans/contract/payment_gateway.{type GatewayStatus}
import modules/plans/domain/plan.{type Plan}
import modules/plans/domain/subscription.{
  type Subscription, type SubscriptionStatus,
}

pub fn to_plan_output(plan: Plan) -> PlanOutput {
  plan.snapshot(plan)
}

/// The checkout session id stays internal: it only matters to the webhook.
pub fn to_subscription_output(
  subscription: Subscription,
  plan: Option(Plan),
) -> SubscriptionOutput {
  let s = subscription.snapshot(subscription)
  SubscriptionOutput(
    id: s.id,
    user_id: s.user_id,
    plan_id: s.plan_id,
    status: s.status,
    gateway_subscription_id: s.gateway_subscription_id,
    gateway_customer_id: s.gateway_customer_id,
    gateway_name: s.gateway_name,
    current_period_start: s.current_period_start,
    current_period_end: s.current_period_end,
    cancel_at_period_end: s.cancel_at_period_end,
    canceled_at: s.canceled_at,
    trial_end: s.trial_end,
    created_at: s.created_at,
    updated_at: s.updated_at,
    plan: option.map(plan, to_plan_output),
  )
}

/// The gateway contract has its own copy of the statuses, so payments never
/// imports the plans domain.
pub fn to_subscription_status(status: GatewayStatus) -> SubscriptionStatus {
  case status {
    payment_gateway.Active -> subscription.Active
    payment_gateway.Trialing -> subscription.Trialing
    payment_gateway.PastDue -> subscription.PastDue
    payment_gateway.Canceled -> subscription.Canceled
    payment_gateway.Incomplete -> subscription.Incomplete
    payment_gateway.Expired -> subscription.Expired
  }
}
