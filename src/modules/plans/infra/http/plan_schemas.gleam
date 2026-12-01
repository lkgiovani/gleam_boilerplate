//// Request bodies (snake_case). Required fields default to "" so a missing one
//// gets the same 400 (and message) as an empty one. `features` is any JSON
//// value: the domain decides whether it is an object.

import gleam/dynamic/decode.{type Decoder}
import gleam/option.{type Option, None, Some}
import modules/plans/domain/plan.{type FeatureValue}
import modules/plans/infra/plan_features

pub type CreatePlanBody {
  CreatePlanBody(
    name: String,
    slug: String,
    description: Option(String),
    price_cents: Option(Int),
    currency: Option(String),
    billing_interval: String,
    features: Option(FeatureValue),
    sort_order: Option(Int),
    gateway_price_id: Option(String),
  )
}

pub fn create_plan_body() -> Decoder(CreatePlanBody) {
  use name <- decode.optional_field("name", "", decode.string)
  use slug <- decode.optional_field("slug", "", decode.string)
  use description <- optional("description", decode.string)
  use price_cents <- optional("price_cents", decode.int)
  use currency <- optional("currency", decode.string)
  use billing_interval <- decode.optional_field(
    "billing_interval",
    "",
    decode.string,
  )
  use features <- optional("features", plan_features.decoder())
  use sort_order <- optional("sort_order", decode.int)
  use gateway_price_id <- optional("gateway_price_id", decode.string)
  decode.success(CreatePlanBody(
    name:,
    slug:,
    description:,
    price_cents:,
    currency:,
    billing_interval:,
    features:,
    sort_order:,
    gateway_price_id:,
  ))
}

pub type UpdatePlanBody {
  UpdatePlanBody(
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

pub fn update_plan_body() -> Decoder(UpdatePlanBody) {
  use name <- optional("name", decode.string)
  use description <- optional("description", decode.string)
  use price_cents <- optional("price_cents", decode.int)
  use currency <- optional("currency", decode.string)
  use billing_interval <- optional("billing_interval", decode.string)
  use features <- optional("features", plan_features.decoder())
  use active <- optional("active", decode.bool)
  use sort_order <- optional("sort_order", decode.int)
  use gateway_price_id <- optional("gateway_price_id", decode.string)
  decode.success(UpdatePlanBody(
    name:,
    description:,
    price_cents:,
    currency:,
    billing_interval:,
    features:,
    active:,
    sort_order:,
    gateway_price_id:,
  ))
}

pub type SubscribeBody {
  SubscribeBody(plan_slug: String, success_url: String, cancel_url: String)
}

pub fn subscribe_body() -> Decoder(SubscribeBody) {
  use plan_slug <- decode.optional_field("plan_slug", "", decode.string)
  use success_url <- decode.optional_field("success_url", "", decode.string)
  use cancel_url <- decode.optional_field("cancel_url", "", decode.string)
  decode.success(SubscribeBody(plan_slug:, success_url:, cancel_url:))
}

pub fn payment_method_id_body() -> Decoder(String) {
  decode.optional_field("payment_method_id", "", decode.string, decode.success)
}

pub fn return_url_body() -> Decoder(String) {
  decode.optional_field("return_url", "", decode.string, decode.success)
}

pub type RefundPaymentBody {
  RefundPaymentBody(
    charge_id: String,
    amount_cents: Option(Int),
    reason: Option(String),
  )
}

pub fn refund_payment_body() -> Decoder(RefundPaymentBody) {
  use charge_id <- decode.optional_field("charge_id", "", decode.string)
  use amount_cents <- optional("amount_cents", positive_int())
  use reason <- optional("reason", decode.string)
  decode.success(RefundPaymentBody(charge_id:, amount_cents:, reason:))
}

fn optional(
  key: String,
  decoder: Decoder(a),
  next: fn(Option(a)) -> Decoder(b),
) -> Decoder(b) {
  decode.optional_field(key, None, decode.map(decoder, Some), next)
}

fn positive_int() -> Decoder(Int) {
  use value <- decode.then(decode.int)
  case value > 0 {
    True -> decode.success(value)
    False -> decode.failure(0, "positive integer")
  }
}
