import gleam/option.{Some}
import gleam/result
import modules/plans/application/dto.{
  type SubscriptionOutput, type UserSubscriptionInput,
}
import modules/plans/application/mappers
import modules/plans/domain/plan_repository.{type PlanRepository}
import modules/plans/domain/subscription
import modules/plans/domain/subscription_repository.{type SubscriptionRepository}
import shared/domain/error.{type AppError}

pub type Deps {
  Deps(subscriptions: SubscriptionRepository, plans: PlanRepository)
}

/// Returns the user's active subscription and its plan.
pub fn execute(
  deps: Deps,
  input: UserSubscriptionInput,
) -> Result(SubscriptionOutput, AppError) {
  use active <- result.try(deps.subscriptions.get_active_by_user_id(
    input.user_id,
  ))
  use plan <- result.map(deps.plans.get_by_id(subscription.plan_id(active)))
  mappers.to_subscription_output(active, Some(plan))
}
