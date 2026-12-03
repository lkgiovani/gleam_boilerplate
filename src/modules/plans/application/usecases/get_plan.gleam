import gleam/bool
import gleam/result
import modules/plans/application/dto.{type GetPlanInput, type PlanOutput}
import modules/plans/application/mappers
import modules/plans/domain/errors
import modules/plans/domain/plan
import modules/plans/domain/plan_repository.{type PlanRepository}
import shared/domain/error.{type AppError}

/// Returns one offered plan by slug. An inactive plan is not found.
pub fn execute(
  plans: PlanRepository,
  input: GetPlanInput,
) -> Result(PlanOutput, AppError) {
  use found <- result.try(plans.get_by_slug(input.slug))
  use <- bool.guard(!plan.is_active(found), Error(errors.plan_not_found()))
  Ok(mappers.to_plan_output(found))
}
