import gleam/result
import modules/plans/application/dto.{type GetPlanInput, type PlanOutput}
import modules/plans/application/mappers
import modules/plans/domain/plan_repository.{type PlanRepository}
import shared/domain/error.{type AppError}

/// Returns one plan by slug.
pub fn execute(
  plans: PlanRepository,
  input: GetPlanInput,
) -> Result(PlanOutput, AppError) {
  plans.get_by_slug(input.slug) |> result.map(mappers.to_plan_output)
}
