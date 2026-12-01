import gleam/bool
import gleam/result
import modules/plans/application/dto.{
  type CheckFeatureAccessInput, type CheckFeatureAccessOutput,
  CheckFeatureAccessOutput,
}
import modules/plans/domain/errors
import modules/plans/domain/plan
import modules/plans/domain/plan_repository.{type PlanRepository}
import modules/plans/domain/subscription
import modules/plans/domain/subscription_repository.{type SubscriptionRepository}
import shared/domain/error.{type AppError}

pub type Deps {
  Deps(subscriptions: SubscriptionRepository, plans: PlanRepository)
}

/// Plan-based feature gating: the user needs an active subscription whose plan
/// includes the feature.
pub fn execute(
  deps: Deps,
  input: CheckFeatureAccessInput,
) -> Result(CheckFeatureAccessOutput, AppError) {
  use active <- result.try(
    deps.subscriptions.get_active_by_user_id(input.user_id)
    |> result.map_error(fn(err) {
      case error.is_not_found(err) {
        True -> errors.active_subscription_required()
        False -> err
      }
    }),
  )
  use found <- result.try(
    deps.plans.get_by_id(subscription.plan_id(active))
    |> result.map_error(fn(err) {
      error.with_cause(errors.failed_to_load_plan(), err.message)
    }),
  )
  use <- bool.guard(
    !plan.has_feature(found, input.feature),
    Error(errors.feature_not_in_plan(input.feature)),
  )
  Ok(CheckFeatureAccessOutput(
    subscription_id: subscription.id(active),
    plan_slug: plan.slug(found),
  ))
}
