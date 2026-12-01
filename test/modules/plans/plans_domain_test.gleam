import gleam/list
import gleam/option.{None, Some}
import gleam/time/timestamp
import modules/plans/domain/errors
import modules/plans/domain/payment_event
import modules/plans/domain/plan.{
  type NewPlan, FeatureBool, FeatureInt, FeatureList, FeatureNull, FeatureObject,
  FeatureString, NewPlan, PlanChanges,
}
import modules/plans/domain/subscription

fn new_plan() -> NewPlan {
  NewPlan(
    name: "Pro",
    slug: "pro",
    description: None,
    price_cents: None,
    currency: None,
    billing_interval: "monthly",
    features: None,
    sort_order: None,
    gateway_price_id: None,
    gateway_name: "stripe",
  )
}

fn valid_plan() -> plan.Plan {
  let assert Ok(created) = plan.create(new_plan())
  created
}

pub fn create_applies_the_defaults_test() {
  let s = plan.snapshot(valid_plan())
  assert s.currency == plan.default_currency
  assert s.features == []
  assert s.active
  assert s.price_cents == 0
  assert s.billing_interval == plan.Monthly
}

pub fn create_rejects_invalid_data_test() {
  let invalid = [
    NewPlan(..new_plan(), name: ""),
    NewPlan(..new_plan(), slug: ""),
    NewPlan(..new_plan(), billing_interval: "weekly"),
    NewPlan(..new_plan(), features: Some(FeatureList([FeatureInt(1)]))),
    NewPlan(..new_plan(), features: Some(FeatureNull)),
  ]
  let assert [name, slug, interval, list_features, null_features] =
    list.map(invalid, plan.create)
  assert name == Error(errors.missing_plan_name())
  assert slug == Error(errors.missing_plan_slug())
  assert interval == Error(errors.invalid_billing_interval())
  assert list_features == Error(errors.invalid_plan_features())
  assert null_features == Error(errors.invalid_plan_features())
}

pub fn an_empty_currency_falls_back_to_the_default_test() {
  let assert Ok(created) =
    plan.create(NewPlan(..new_plan(), currency: Some("")))
  assert plan.snapshot(created).currency == "BRL"
}

pub fn apply_holds_updates_to_the_creation_rules_test() {
  let original = valid_plan()
  assert plan.apply(original, PlanChanges(..plan.no_changes, name: Some("")))
    == Error(errors.missing_plan_name())
  assert plan.apply(
      original,
      PlanChanges(..plan.no_changes, billing_interval: Some("weekly")),
    )
    == Error(errors.invalid_billing_interval())
  assert plan.apply(
      original,
      PlanChanges(..plan.no_changes, currency: Some("")),
    )
    == Error(errors.invalid_plan_currency())
}

pub fn apply_is_all_or_nothing_test() {
  let original = valid_plan()
  let assert Error(_) =
    plan.apply(
      original,
      PlanChanges(
        ..plan.no_changes,
        name: Some("Enterprise"),
        billing_interval: Some("weekly"),
      ),
    )
  // Values are immutable: the original plan is untouched by construction.
  assert plan.snapshot(original).name == "Pro"
}

pub fn apply_and_deactivate_test() {
  let assert Ok(changed) =
    plan.apply(
      valid_plan(),
      PlanChanges(
        ..plan.no_changes,
        name: Some("Enterprise"),
        price_cents: Some(4990),
        billing_interval: Some("yearly"),
      ),
    )
  let s = plan.snapshot(changed)
  assert s.name == "Enterprise"
  assert s.price_cents == 4990
  assert s.billing_interval == plan.Yearly
  assert s.slug == "pro"

  assert !plan.snapshot(plan.deactivate(changed)).active
}

pub fn a_plan_without_gateway_price_cannot_be_sold_test() {
  let original = valid_plan()
  assert plan.checkout_price_id(original)
    == Error(errors.missing_gateway_price())

  let assert Ok(priced) =
    plan.apply(
      original,
      PlanChanges(..plan.no_changes, gateway_price_id: Some("price_1")),
    )
  assert plan.checkout_price_id(priced) == Ok("price_1")
}

pub fn has_feature_reads_truthy_values_only_test() {
  let assert Ok(featured) =
    plan.create(
      NewPlan(
        ..new_plan(),
        features: Some(
          FeatureObject([
            #("export", FeatureBool(True)),
            #("api", FeatureBool(False)),
            #("seats", FeatureInt(5)),
            #("none", FeatureInt(0)),
            #("tier", FeatureString("gold")),
            #("off", FeatureString("false")),
            #("nested", FeatureObject([])),
            #("empty", FeatureNull),
          ]),
        ),
      ),
    )

  let granted =
    [
      "export", "api", "seats", "none", "tier", "off", "nested", "empty",
      "missing",
    ]
    |> list.filter(plan.has_feature(featured, _))
  assert granted == ["export", "seats", "tier", "nested"]
}

pub fn subscription_lifecycle_test() {
  let pending =
    subscription.start_checkout(
      user_id: 1,
      plan_id: 2,
      gateway_name: "stripe",
      gateway_customer_id: "cus_1",
      checkout_session_id: Some("cs_1"),
    )
  assert subscription.status(pending) == subscription.Incomplete
  assert !subscription.grants_access(subscription.status(pending))

  let active = subscription.activate(pending, Some("sub_1"))
  assert subscription.status(active) == subscription.Active
  assert subscription.gateway_subscription_id(active) == Some("sub_1")

  let past_due = subscription.mark_past_due(active)
  assert subscription.status(past_due) == subscription.PastDue
  assert !subscription.grants_access(subscription.PastDue)

  let period_end = timestamp.from_unix_seconds(1_800_000_000)
  let paid = subscription.confirm_payment(past_due, None, Some(period_end))
  assert subscription.status(paid) == subscription.Active
  assert subscription.snapshot(paid).current_period_end == Some(period_end)

  let first_cancel = timestamp.from_unix_seconds(1_800_000_100)
  let canceled = subscription.cancel(paid, first_cancel)
  let canceled_again =
    subscription.cancel(canceled, timestamp.from_unix_seconds(1_900_000_000))
  assert subscription.status(canceled_again) == subscription.Canceled
  assert subscription.snapshot(canceled_again).canceled_at == Some(first_cancel)
}

pub fn activation_without_a_gateway_reference_keeps_it_empty_test() {
  let pending =
    subscription.start_checkout(
      user_id: 1,
      plan_id: 2,
      gateway_name: "stripe",
      gateway_customer_id: "cus_1",
      checkout_session_id: Some(""),
    )
  let active = subscription.activate(pending, Some(""))
  assert subscription.gateway_subscription_id(active) == None
  assert subscription.snapshot(pending).checkout_session_id == None
}

pub fn sync_from_gateway_applies_a_reported_status_test() {
  let active =
    subscription.start_checkout(
      user_id: 1,
      plan_id: 2,
      gateway_name: "stripe",
      gateway_customer_id: "cus_1",
      checkout_session_id: None,
    )
    |> subscription.activate(Some("sub_1"))

  let trialing =
    subscription.sync_from_gateway(active, Some(subscription.Trialing), True)
  assert subscription.status(trialing) == subscription.Trialing
  assert subscription.snapshot(trialing).cancel_at_period_end

  let unchanged = subscription.sync_from_gateway(trialing, None, False)
  assert subscription.status(unchanged) == subscription.Trialing
  assert !subscription.snapshot(unchanged).cancel_at_period_end
}

pub fn payment_event_payload_defaults_to_an_empty_object_test() {
  let event =
    payment_event.create(
      gateway_name: "stripe",
      gateway_event_id: "evt_1",
      event_type: "unknown",
      payload: "",
    )
  assert event.payload == "{}"
  assert !event.processed

  let failed = payment_event.mark_failed(event, "boom")
  assert failed.error == Some("boom")
  assert !failed.processed

  let processed = payment_event.mark_processed(failed, timestamp.system_time())
  assert processed.processed
  assert processed.error == None
}
