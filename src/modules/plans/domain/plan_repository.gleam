import modules/plans/domain/plan.{type Plan}
import shared/domain/error.{type AppError}

/// Stores the plan catalog. Lookups fail with NOT_FOUND
/// (`errors.plan_not_found`).
pub type PlanRepository {
  PlanRepository(
    /// Returns the plan as persisted (id filled). CONFLICT when the slug is
    /// taken.
    add: fn(Plan) -> Result(Plan, AppError),
    /// Returns the plan as persisted (updated_at filled).
    save: fn(Plan) -> Result(Plan, AppError),
    get_by_id: fn(Int) -> Result(Plan, AppError),
    get_by_slug: fn(String) -> Result(Plan, AppError),
    /// The plan a gateway price belongs to, active or not:
    /// (gateway name, price id).
    get_by_gateway_price_id: fn(String, String) -> Result(Plan, AppError),
    /// Active plans in catalog order (sort_order, then id).
    list_active: fn() -> Result(List(Plan), AppError),
  )
}
