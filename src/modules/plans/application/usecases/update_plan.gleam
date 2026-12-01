import gleam/result
import modules/plans/application/dto.{type PlanOutput, type UpdatePlanInput}
import modules/plans/application/mappers
import modules/plans/domain/plan
import modules/plans/domain/plan_repository.{type PlanRepository}
import shared/domain/error.{type AppError}

/// Changes a plan under the same rules as its creation.
pub fn execute(
  plans: PlanRepository,
  input: UpdatePlanInput,
) -> Result(PlanOutput, AppError) {
  use found <- result.try(plans.get_by_id(input.plan_id))
  use changed <- result.try(plan.apply(found, input.changes))
  plans.save(changed) |> result.map(mappers.to_plan_output)
}
