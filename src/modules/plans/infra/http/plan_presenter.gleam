//// Response bodies (snake_case). Nullable fields are omitted.

import gleam/json.{type Json}
import gleam/option.{type Option, Some}
import gleam/time/calendar
import gleam/time/timestamp.{type Timestamp}
import modules/plans/application/dto.{
  type CheckFeatureAccessOutput, type CreateBillingPortalOutput, type PlanOutput,
  type RefundPaymentOutput, type SubscribeOutput, type SubscriptionOutput,
  type SubscriptionStatusOutput,
}
import modules/plans/domain/plan
import modules/plans/domain/subscription
import modules/plans/infra/plan_features

pub fn plan(output: PlanOutput) -> Json {
  let p = output
  [
    Some(#("id", json.int(p.id))),
    Some(#("name", json.string(p.name))),
    Some(#("slug", json.string(p.slug))),
    optional("description", option.map(p.description, json.string)),
    Some(#("price_cents", json.int(p.price_cents))),
    Some(#("currency", json.string(p.currency))),
    Some(#(
      "billing_interval",
      json.string(plan.billing_interval_to_string(p.billing_interval)),
    )),
    Some(#("features", plan_features.features_to_json(p.features))),
    Some(#("active", json.bool(p.active))),
    Some(#("sort_order", json.int(p.sort_order))),
    optional("gateway_price_id", option.map(p.gateway_price_id, json.string)),
    Some(#("gateway_name", json.string(p.gateway_name))),
    Some(#("created_at", iso8601(p.created_at))),
    optional("updated_at", option.map(p.updated_at, iso8601)),
  ]
  |> option.values
  |> json.object
}

pub fn plans(plans: List(PlanOutput)) -> Json {
  json.array(plans, plan)
}

pub fn subscription(output: SubscriptionOutput) -> Json {
  let s = output
  [
    Some(#("id", json.int(s.id))),
    Some(#("user_id", json.int(s.user_id))),
    Some(#("plan_id", json.int(s.plan_id))),
    Some(#("status", json.string(subscription.status_to_string(s.status)))),
    optional(
      "gateway_subscription_id",
      option.map(s.gateway_subscription_id, json.string),
    ),
    optional(
      "gateway_customer_id",
      option.map(s.gateway_customer_id, json.string),
    ),
    Some(#("gateway_name", json.string(s.gateway_name))),
    optional(
      "current_period_start",
      option.map(s.current_period_start, iso8601),
    ),
    optional("current_period_end", option.map(s.current_period_end, iso8601)),
    Some(#("cancel_at_period_end", json.bool(s.cancel_at_period_end))),
    optional("canceled_at", option.map(s.canceled_at, iso8601)),
    optional("trial_end", option.map(s.trial_end, iso8601)),
    Some(#("created_at", iso8601(s.created_at))),
    optional("updated_at", option.map(s.updated_at, iso8601)),
    optional("plan", option.map(s.plan, plan)),
  ]
  |> option.values
  |> json.object
}

pub fn checkout(session: SubscribeOutput) -> Json {
  json.object([
    #("session_id", json.string(session.session_id)),
    #("session_url", json.string(session.session_url)),
  ])
}

pub fn subscription_status(status: SubscriptionStatusOutput) -> Json {
  [
    Some(#("status", json.string(status.status))),
    optional(
      "current_period_start",
      option.map(status.current_period_start, iso8601),
    ),
    optional(
      "current_period_end",
      option.map(status.current_period_end, iso8601),
    ),
    Some(#("cancel_at_period_end", json.bool(status.cancel_at_period_end))),
  ]
  |> option.values
  |> json.object
}

pub fn refund(refund: RefundPaymentOutput) -> Json {
  json.object([
    #("refund_id", json.string(refund.refund_id)),
    #("status", json.string(refund.status)),
  ])
}

pub fn portal(portal: CreateBillingPortalOutput) -> Json {
  json.object([#("url", json.string(portal.url))])
}

/// What a route behind `feature_gate.require_feature` may answer with.
pub fn feature_access(access: CheckFeatureAccessOutput) -> Json {
  json.object([
    #("subscription_id", json.int(access.subscription_id)),
    #("plan_slug", json.string(access.plan_slug)),
  ])
}

pub fn message(text: String) -> Json {
  json.object([#("message", json.string(text))])
}

fn optional(key: String, value: Option(Json)) -> Option(#(String, Json)) {
  option.map(value, fn(value) { #(key, value) })
}

fn iso8601(at: Timestamp) -> Json {
  json.string(timestamp.to_rfc3339(at, calendar.utc_offset))
}
