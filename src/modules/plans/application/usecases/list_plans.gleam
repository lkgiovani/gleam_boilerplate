import gleam/list
import gleam/result
import modules/plans/application/dto.{type PlanOutput}
import modules/plans/application/mappers
import modules/plans/domain/plan_repository.{type PlanRepository}
import shared/domain/error.{type AppError}

/// Returns the active plans in catalog order.
pub fn execute(
  plans: PlanRepository,
  _input: Nil,
) -> Result(List(PlanOutput), AppError) {
  plans.list_active() |> result.map(list.map(_, mappers.to_plan_output))
}
