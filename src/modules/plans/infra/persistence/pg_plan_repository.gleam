import gleam/dynamic/decode.{type Decoder}
import gleam/json
import gleam/result
import gleam/time/timestamp
import modules/plans/domain/errors
import modules/plans/domain/plan.{type Plan, PlanSnapshot}
import modules/plans/domain/plan_repository.{type PlanRepository, PlanRepository}
import modules/plans/infra/plan_features
import pog
import shared/domain/error.{type AppError}
import shared/infra/persistence/postgres

const entity = "Plan"

const columns =
  "id, name, slug, description, price_cents, currency, billing_interval,
  features::text, active, sort_order, gateway_price_id, gateway_name, created_at, updated_at"

pub fn new(db: pog.Connection) -> PlanRepository {
  PlanRepository(
    add: add(db, _),
    save: save(db, _),
    get_by_id: fn(id) { first(db, "id = $1", pog.int(id)) },
    get_by_slug: fn(slug) { first(db, "slug = $1", pog.text(slug)) },
    get_by_gateway_price_id: fn(gateway_name, price_id) {
      pog.query(
        "SELECT "
        <> columns
        <> " FROM plans WHERE gateway_name = $1 AND gateway_price_id = $2
           ORDER BY active DESC, id LIMIT 1",
      )
      |> pog.parameter(pog.text(gateway_name))
      |> pog.parameter(pog.text(price_id))
      |> pog.returning(row_decoder())
      |> pog.execute(db)
      |> postgres.single(entity:, not_found: errors.plan_not_found())
    },
    list_active: fn() { list_active(db) },
  )
}

fn add(db: pog.Connection, new_plan: Plan) -> Result(Plan, AppError) {
  let s = plan.snapshot(new_plan)
  let sql = "
    INSERT INTO plans (name, slug, description, price_cents, currency, billing_interval,
                       features, active, sort_order, gateway_price_id, gateway_name,
                       created_at, updated_at)
    VALUES ($1, $2, $3, $4, $5, $6, $7::text::jsonb, $8, $9, $10, $11, $12, $12)
    RETURNING " <> columns

  pog.query(sql)
  |> pog.parameter(pog.text(s.name))
  |> pog.parameter(pog.text(s.slug))
  |> pog.parameter(pog.nullable(pog.text, s.description))
  |> pog.parameter(pog.int(s.price_cents))
  |> pog.parameter(pog.text(s.currency))
  |> pog.parameter(
    pog.text(plan.billing_interval_to_string(s.billing_interval)),
  )
  |> pog.parameter(pog.text(features_text(s.features)))
  |> pog.parameter(pog.bool(s.active))
  |> pog.parameter(pog.int(s.sort_order))
  |> pog.parameter(pog.nullable(pog.text, s.gateway_price_id))
  |> pog.parameter(pog.text(s.gateway_name))
  |> pog.parameter(pog.timestamp(s.created_at))
  |> pog.returning(row_decoder())
  |> pog.execute(db)
  |> postgres.single(entity:, not_found: errors.plan_not_found())
}

fn save(db: pog.Connection, changed: Plan) -> Result(Plan, AppError) {
  let s = plan.snapshot(changed)
  let sql = "
    UPDATE plans
       SET name = $2, slug = $3, description = $4, price_cents = $5, currency = $6,
           billing_interval = $7, features = $8::text::jsonb, active = $9,
           sort_order = $10, gateway_price_id = $11, gateway_name = $12, updated_at = $13
     WHERE id = $1
    RETURNING " <> columns

  pog.query(sql)
  |> pog.parameter(pog.int(s.id))
  |> pog.parameter(pog.text(s.name))
  |> pog.parameter(pog.text(s.slug))
  |> pog.parameter(pog.nullable(pog.text, s.description))
  |> pog.parameter(pog.int(s.price_cents))
  |> pog.parameter(pog.text(s.currency))
  |> pog.parameter(
    pog.text(plan.billing_interval_to_string(s.billing_interval)),
  )
  |> pog.parameter(pog.text(features_text(s.features)))
  |> pog.parameter(pog.bool(s.active))
  |> pog.parameter(pog.int(s.sort_order))
  |> pog.parameter(pog.nullable(pog.text, s.gateway_price_id))
  |> pog.parameter(pog.text(s.gateway_name))
  |> pog.parameter(pog.timestamp(timestamp.system_time()))
  |> pog.returning(row_decoder())
  |> pog.execute(db)
  |> postgres.single(entity:, not_found: errors.plan_not_found())
}

fn first(
  db: pog.Connection,
  condition: String,
  value: pog.Value,
) -> Result(Plan, AppError) {
  pog.query("SELECT " <> columns <> " FROM plans WHERE " <> condition)
  |> pog.parameter(value)
  |> pog.returning(row_decoder())
  |> pog.execute(db)
  |> postgres.single(entity:, not_found: errors.plan_not_found())
}

fn list_active(db: pog.Connection) -> Result(List(Plan), AppError) {
  pog.query(
    "SELECT " <> columns <> " FROM plans WHERE active ORDER BY sort_order, id",
  )
  |> pog.returning(row_decoder())
  |> pog.execute(db)
  |> result.map(fn(returned) { returned.rows })
  |> result.map_error(postgres.to_app_error(_, entity))
}

fn features_text(features: plan.Features) -> String {
  features |> plan_features.features_to_json |> json.to_string
}

fn row_decoder() -> Decoder(Plan) {
  let optional_timestamp = decode.optional(pog.timestamp_decoder())
  use id <- decode.field(0, decode.int)
  use name <- decode.field(1, decode.string)
  use slug <- decode.field(2, decode.string)
  use description <- decode.field(3, decode.optional(decode.string))
  use price_cents <- decode.field(4, decode.int)
  use currency <- decode.field(5, decode.string)
  use billing_interval <- decode.field(6, billing_interval_decoder())
  use features <- decode.field(7, decode.string)
  use active <- decode.field(8, decode.bool)
  use sort_order <- decode.field(9, decode.int)
  use gateway_price_id <- decode.field(10, decode.optional(decode.string))
  use gateway_name <- decode.field(11, decode.string)
  use created_at <- decode.field(12, pog.timestamp_decoder())
  use updated_at <- decode.field(13, optional_timestamp)
  decode.success(
    plan.restore(PlanSnapshot(
      id:,
      name:,
      slug:,
      description:,
      price_cents:,
      currency:,
      billing_interval:,
      features: plan_features.parse_features(features),
      active:,
      sort_order:,
      gateway_price_id:,
      gateway_name:,
      created_at:,
      updated_at:,
    )),
  )
}

fn billing_interval_decoder() -> Decoder(plan.BillingInterval) {
  use raw <- decode.then(decode.string)
  case plan.parse_billing_interval(raw) {
    Ok(interval) -> decode.success(interval)
    Error(_) -> decode.failure(plan.Monthly, "BillingInterval")
  }
}
