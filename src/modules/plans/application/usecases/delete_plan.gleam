import gleam/result
import modules/plans/application/dto.{type DeletePlanInput}
import modules/plans/domain/plan
import modules/plans/domain/plan_repository.{type PlanRepository}
import shared/domain/error.{type AppError}

/// Takes a plan off the catalog (soft delete).
pub fn execute(
  plans: PlanRepository,
  input: DeletePlanInput,
) -> Result(Nil, AppError) {
  use found <- result.try(plans.get_by_id(input.plan_id))
  plans.save(plan.deactivate(found)) |> result.replace(Nil)
}
