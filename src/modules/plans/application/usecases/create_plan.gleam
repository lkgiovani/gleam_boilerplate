import gleam/result
import modules/plans/application/dto.{type CreatePlanInput, type PlanOutput}
import modules/plans/application/mappers
import modules/plans/domain/plan.{NewPlan}
import modules/plans/domain/plan_repository.{type PlanRepository}
import shared/domain/error.{type AppError}

pub type Deps {
  Deps(plans: PlanRepository, gateway_name: String)
}

/// Adds a plan to the catalog. Its gateway price belongs to the active gateway.
pub fn execute(
  deps: Deps,
  input: CreatePlanInput,
) -> Result(PlanOutput, AppError) {
  use new_plan <- result.try(
    plan.create(NewPlan(
      name: input.name,
      slug: input.slug,
      description: input.description,
      price_cents: input.price_cents,
      currency: input.currency,
      billing_interval: input.billing_interval,
      features: input.features,
      sort_order: input.sort_order,
      gateway_price_id: input.gateway_price_id,
      gateway_name: deps.gateway_name,
    )),
  )
  deps.plans.add(new_plan) |> result.map(mappers.to_plan_output)
}
