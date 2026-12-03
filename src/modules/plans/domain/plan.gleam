import gleam/bool
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/time/timestamp.{type Timestamp}
import modules/plans/domain/errors
import shared/domain/error.{type AppError}

/// Used when a plan is created without a currency.
pub const default_currency = "BRL"

pub type BillingInterval {
  Monthly
  Yearly
  Lifetime
}

/// A JSON value inside `features`. The domain only needs to tell a granted
/// feature from a denied one, but keeps the whole value to give it back.
pub type FeatureValue {
  FeatureBool(Bool)
  FeatureInt(Int)
  FeatureFloat(Float)
  FeatureString(String)
  FeatureNull
  FeatureList(List(FeatureValue))
  FeatureObject(List(#(String, FeatureValue)))
}

/// The features a plan grants, as the fields of a JSON object
/// (`{ "export": true, "seats": 5 }`).
pub type Features =
  List(#(String, FeatureValue))

pub type PlanSnapshot {
  PlanSnapshot(
    id: Int,
    name: String,
    slug: String,
    description: Option(String),
    price_cents: Int,
    currency: String,
    billing_interval: BillingInterval,
    features: Features,
    active: Bool,
    sort_order: Int,
    gateway_price_id: Option(String),
    gateway_name: String,
    created_at: Timestamp,
    updated_at: Option(Timestamp),
  )
}

/// A subscription plan offered to users.
pub opaque type Plan {
  Plan(state: PlanSnapshot)
}

/// The data needed to create a plan. `billing_interval` and `features` are
/// validated here, not by the caller.
pub type NewPlan {
  NewPlan(
    name: String,
    slug: String,
    description: Option(String),
    price_cents: Option(Int),
    currency: Option(String),
    billing_interval: String,
    features: Option(FeatureValue),
    sort_order: Option(Int),
    gateway_price_id: Option(String),
    /// The gateway that owns `gateway_price_id`.
    gateway_name: String,
  )
}

/// A partial update: `None` fields are left untouched.
pub type PlanChanges {
  PlanChanges(
    name: Option(String),
    description: Option(String),
    price_cents: Option(Int),
    currency: Option(String),
    billing_interval: Option(String),
    features: Option(FeatureValue),
    active: Option(Bool),
    sort_order: Option(Int),
    gateway_price_id: Option(String),
  )
}

pub const no_changes =
  PlanChanges(
    name: None,
    description: None,
    price_cents: None,
    currency: None,
    billing_interval: None,
    features: None,
    active: None,
    sort_order: None,
    gateway_price_id: None,
  )

pub fn parse_billing_interval(
  raw: String,
) -> Result(BillingInterval, AppError) {
  case raw {
    "monthly" -> Ok(Monthly)
    "yearly" -> Ok(Yearly)
    "lifetime" -> Ok(Lifetime)
    _ -> Error(errors.invalid_billing_interval())
  }
}

pub fn billing_interval_to_string(interval: BillingInterval) -> String {
  case interval {
    Monthly -> "monthly"
    Yearly -> "yearly"
    Lifetime -> "lifetime"
  }
}

/// Validates the data and creates an active plan.
pub fn create(params: NewPlan) -> Result(Plan, AppError) {
  use <- bool.guard(params.name == "", Error(errors.missing_plan_name()))
  use <- bool.guard(params.slug == "", Error(errors.missing_plan_slug()))
  use billing_interval <- result.try(parse_billing_interval(
    params.billing_interval,
  ))
  use features <- result.map(normalize_features(params.features))

  Plan(PlanSnapshot(
    id: 0,
    name: params.name,
    slug: params.slug,
    description: params.description,
    price_cents: option.unwrap(params.price_cents, 0),
    currency: case params.currency {
      None | Some("") -> default_currency
      Some(currency) -> currency
    },
    billing_interval:,
    features:,
    active: True,
    sort_order: option.unwrap(params.sort_order, 0),
    gateway_price_id: params.gateway_price_id,
    gateway_name: params.gateway_name,
    created_at: timestamp.system_time(),
    updated_at: None,
  ))
}

/// Rebuilds a plan from storage. For repositories only.
pub fn restore(snapshot: PlanSnapshot) -> Plan {
  Plan(snapshot)
}

pub fn snapshot(plan: Plan) -> PlanSnapshot {
  plan.state
}

pub fn id(plan: Plan) -> Int {
  plan.state.id
}

/// Whether the plan is offered: an inactive plan takes no new subscriptions
/// and is not shown publicly.
pub fn is_active(plan: Plan) -> Bool {
  plan.state.active
}

pub fn slug(plan: Plan) -> String {
  plan.state.slug
}

/// Changes the plan under the same rules that govern its creation. Nothing
/// changes when any field is invalid.
pub fn apply(plan: Plan, changes: PlanChanges) -> Result(Plan, AppError) {
  let state = plan.state
  use name <- result.try(case changes.name {
    Some("") -> Error(errors.missing_plan_name())
    Some(name) -> Ok(name)
    None -> Ok(state.name)
  })
  use billing_interval <- result.try(case changes.billing_interval {
    Some(raw) -> parse_billing_interval(raw)
    None -> Ok(state.billing_interval)
  })
  use features <- result.try(case changes.features {
    Some(_) -> normalize_features(changes.features)
    None -> Ok(state.features)
  })
  use currency <- result.map(case changes.currency {
    Some("") -> Error(errors.invalid_plan_currency())
    Some(currency) -> Ok(currency)
    None -> Ok(state.currency)
  })

  Plan(
    PlanSnapshot(
      ..state,
      name:,
      billing_interval:,
      features:,
      currency:,
      description: option.or(changes.description, state.description),
      price_cents: option.unwrap(changes.price_cents, state.price_cents),
      active: option.unwrap(changes.active, state.active),
      sort_order: option.unwrap(changes.sort_order, state.sort_order),
      gateway_price_id: option.or(
        changes.gateway_price_id,
        state.gateway_price_id,
      ),
    ),
  )
}

/// Takes the plan off the catalog (soft delete).
pub fn deactivate(plan: Plan) -> Plan {
  Plan(PlanSnapshot(..plan.state, active: False))
}

/// The gateway price a checkout must use.
pub fn checkout_price_id(plan: Plan) -> Result(String, AppError) {
  case plan.state.gateway_price_id {
    None | Some("") -> Error(errors.missing_gateway_price())
    Some(price_id) -> Ok(price_id)
  }
}

/// Whether the plan grants a feature: the key must exist in `features` with a
/// truthy value.
pub fn has_feature(plan: Plan, feature: String) -> Bool {
  case list.key_find(plan.state.features, feature) {
    Error(Nil) | Ok(FeatureNull) -> False
    Ok(FeatureBool(granted)) -> granted
    Ok(FeatureInt(value)) -> value != 0
    Ok(FeatureFloat(value)) -> value != 0.0
    Ok(FeatureString(value)) -> value != "" && value != "false"
    Ok(FeatureList(_)) | Ok(FeatureObject(_)) -> True
  }
}

fn normalize_features(raw: Option(FeatureValue)) -> Result(Features, AppError) {
  case raw {
    None -> Ok([])
    Some(FeatureObject(fields)) -> Ok(fields)
    Some(_) -> Error(errors.invalid_plan_features())
  }
}
