import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import gleam/time/duration
import gleam/time/timestamp
import modules/payments/infra/mock/mock_payment_gateway.{type Mock}
import modules/plans/application/dto.{
  CheckFeatureAccessInput, CheckFeatureAccessOutput, HandleWebhookInput,
  SubscribeInput, UserSubscriptionInput,
}
import modules/plans/application/usecases/cancel_subscription
import modules/plans/application/usecases/check_feature_access
import modules/plans/application/usecases/get_subscription_status
import modules/plans/application/usecases/handle_webhook
import modules/plans/application/usecases/subscribe
import modules/plans/contract/payment_gateway.{
  type EventKind, CheckoutCompleted, GatewayEvent, PaymentFailed,
  PaymentSucceeded, SubscriptionUpdated, Unknown,
}
import modules/plans/domain/errors
import modules/plans/domain/payment_event.{type PaymentEvent}
import modules/plans/domain/plan.{FeatureBool, FeatureObject, NewPlan}
import modules/plans/domain/subscription.{type Subscription}
import modules/plans/domain/subscription_repository.{SubscriptionRepository}
import modules/users/contract/accounts.{Account, Accounts}
import shared/domain/error
import support/in_memory_plans.{type PlansTables}
import support/table

type Harness {
  Harness(tables: PlansTables, gateway: Mock)
}

fn harness() -> Harness {
  Harness(
    tables: in_memory_plans.tables(),
    gateway: mock_payment_gateway.start("stripe"),
  )
}

fn add_plan(h: Harness, slug: String, price_id: option.Option(String)) -> Int {
  let assert Ok(new_plan) =
    plan.create(NewPlan(
      name: "Pro",
      slug:,
      description: None,
      price_cents: Some(4990),
      currency: None,
      billing_interval: "monthly",
      features: Some(FeatureObject([#("export", FeatureBool(True))])),
      sort_order: None,
      gateway_price_id: price_id,
      gateway_name: "stripe",
    ))
  let assert Ok(stored) =
    in_memory_plans.plan_repository(h.tables).add(new_plan)
  plan.id(stored)
}

fn accounts() -> accounts.Accounts {
  let account =
    Account(
      id: 1,
      name: "Ana",
      email: "ana@example.com",
      img_url: None,
      admin: False,
      active: True,
      email_verified: True,
      source: "LOCAL",
      metadata: None,
      last_access: None,
      created_at: timestamp.system_time(),
      updated_at: None,
      token_version: 0,
    )
  Accounts(
    register: fn(_) { Error(error.internal("unused")) },
    authenticate: fn(_, _) { Error(error.internal("unused")) },
    get: fn(id) { Ok(Account(..account, id:)) },
    get_by_email: fn(_) { Error(error.internal("unused")) },
    confirm_email: fn(_) { Error(error.internal("unused")) },
    change_password: fn(_, _, _) { Error(error.internal("unused")) },
    reset_password: fn(_, _) { Error(error.internal("unused")) },
    record_access: fn(_, _) { Error(error.internal("unused")) },
    revoke_sessions: fn(_) { Error(error.internal("unused")) },
  )
}

fn subscribe_deps(h: Harness) -> subscribe.Deps {
  subscribe.Deps(
    plans: in_memory_plans.plan_repository(h.tables),
    subscriptions: in_memory_plans.subscription_repository(h.tables),
    customers: in_memory_plans.billing_customer_repository(h.tables),
    accounts: accounts(),
    gateway: mock_payment_gateway.billing(h.gateway),
    is_allowed_return_url: fn(url) { string.starts_with(url, "http://x/") },
  )
}

fn checkout(h: Harness, user_id: Int, slug: String) {
  subscribe.execute(
    subscribe_deps(h),
    SubscribeInput(
      user_id:,
      plan_slug: slug,
      success_url: "http://x/s",
      cancel_url: "http://x/c",
    ),
  )
}

fn subscriptions(h: Harness) -> List(Subscription) {
  table.values(h.tables.subscriptions)
  |> list.sort(fn(a, b) { int.compare(subscription.id(a), subscription.id(b)) })
}

// Subscribe

pub fn subscribe_creates_the_gateway_customer_once_and_reuses_it_test() {
  let h = harness()
  add_plan(h, "pro", Some("price_pro"))

  let assert Ok(first) = checkout(h, 1, "pro")
  assert first.session_id == "cs_mock_session_123"

  // The first checkout is still incomplete, so the user may open another one.
  let assert Ok(_) = checkout(h, 1, "pro")

  let customers =
    mock_payment_gateway.calls(h.gateway)
    |> list.filter(fn(call) {
      case call {
        mock_payment_gateway.CreateCustomer(_) -> True
        _ -> False
      }
    })
  assert list.length(customers) == 1
  assert list.length(subscriptions(h)) == 2
  let assert [pending, ..] = subscriptions(h)
  let s = subscription.snapshot(pending)
  assert s.status == subscription.Incomplete
  assert s.gateway_customer_id == Some("cus_mock_ana@example.com")
  assert s.checkout_session_id == Some("cs_mock_session_123")
}

pub fn subscribe_rejects_a_user_already_entitled_without_calling_the_gateway_test() {
  let h = harness()
  add_plan(h, "pro", Some("price_pro"))
  let assert Ok(_) = checkout(h, 1, "pro")
  let assert [pending] = subscriptions(h)
  let assert Ok(_) =
    in_memory_plans.subscription_repository(h.tables).save(
      subscription.activate(pending, Some("sub_1")),
    )
  let calls_before = list.length(mock_payment_gateway.calls(h.gateway))

  assert checkout(h, 1, "pro") == Error(errors.already_subscribed())
  assert list.length(mock_payment_gateway.calls(h.gateway)) == calls_before
}

pub fn subscribe_needs_a_plan_with_a_gateway_price_test() {
  let h = harness()
  add_plan(h, "free", None)
  assert checkout(h, 1, "free") == Error(errors.missing_gateway_price())
  assert checkout(h, 1, "nope") == Error(errors.plan_not_found())
  assert mock_payment_gateway.calls(h.gateway) == []
}

pub fn a_gateway_failure_is_reportable_and_keeps_the_cause_test() {
  let h = harness()
  add_plan(h, "pro", Some("price_pro"))
  mock_payment_gateway.fail(
    h.gateway,
    "create_checkout_session",
    "card_declined",
  )

  let assert Error(err) = checkout(h, 1, "pro")
  assert err.message == "failed to create checkout session"
  assert err.reportable
  assert err.cause == Some("card_declined")
  assert subscriptions(h) == []
}

// Webhook

fn webhook_deps(h: Harness) -> handle_webhook.Deps {
  let stores =
    handle_webhook.Stores(
      subscriptions: in_memory_plans.subscription_repository(h.tables),
      events: in_memory_plans.payment_event_repository(h.tables),
      plans: in_memory_plans.plan_repository(h.tables),
    )
  handle_webhook.Deps(
    events: stores.events,
    in_tx: fn(work) {
      let rollbacks = in_memory_plans.checkpoints(h.tables)
      case work(stores) {
        Ok(value) -> Ok(value)
        Error(err) -> {
          list.each(rollbacks, fn(rollback) { rollback() })
          Error(err)
        }
      }
    },
    log_info: fn(_) { Nil },
    log_warning: fn(_) { Nil },
    gateway: mock_payment_gateway.billing(h.gateway),
  )
}

fn deliver(deps: handle_webhook.Deps, id: String, kind: EventKind) {
  handle_webhook.execute(
    deps,
    HandleWebhookInput(
      gateway_name: "stripe",
      event: GatewayEvent(
        gateway_event_id: id,
        kind:,
        raw_payload: "{}",
        occurred_at: None,
      ),
    ),
  )
}

fn completed(session: String, customer: String, sub: String) -> EventKind {
  CheckoutCompleted(
    checkout_session_ref: Some(session),
    customer_ref: Some(customer),
    subscription_ref: Some(sub),
    paid: True,
  )
}

fn event(h: Harness, id: String) -> PaymentEvent {
  let assert Ok(logged) =
    in_memory_plans.payment_event_repository(h.tables).get_by_gateway_event_id(
      "stripe",
      id,
    )
  logged
}

pub fn checkout_completed_activates_the_paid_session_test() {
  let h = harness()
  add_plan(h, "pro", Some("price_pro"))
  mock_payment_gateway.set_next_checkout_session_id(h.gateway, "cs_first")
  let assert Ok(_) = checkout(h, 1, "pro")
  mock_payment_gateway.set_next_checkout_session_id(h.gateway, "cs_paid")
  let assert Ok(_) = checkout(h, 1, "pro")

  let deps = webhook_deps(h)
  assert deliver(
      deps,
      "evt_1",
      completed("cs_paid", "cus_mock_ana@example.com", "sub_1"),
    )
    == Ok(Nil)

  let assert [first, paid] = subscriptions(h)
  assert subscription.status(first) == subscription.Incomplete
  assert subscription.status(paid) == subscription.Active
  assert subscription.gateway_subscription_id(paid) == Some("sub_1")
  assert event(h, "evt_1").processed
  assert event(h, "evt_1").event_type == "checkout_completed"
}

pub fn without_a_session_the_customer_open_checkout_is_activated_test() {
  let h = harness()
  add_plan(h, "pro", Some("price_pro"))
  let assert Ok(_) = checkout(h, 1, "pro")

  let kind =
    CheckoutCompleted(
      checkout_session_ref: None,
      customer_ref: Some("cus_mock_ana@example.com"),
      subscription_ref: Some("sub_legacy"),
      paid: True,
    )
  assert deliver(webhook_deps(h), "evt_1", kind) == Ok(Nil)

  let assert [active] = subscriptions(h)
  assert subscription.status(active) == subscription.Active
  assert subscription.gateway_subscription_id(active) == Some("sub_legacy")
}

pub fn a_duplicate_delivery_is_applied_once_test() {
  let h = harness()
  add_plan(h, "pro", Some("price_pro"))
  let assert Ok(_) = checkout(h, 1, "pro")
  let deps = webhook_deps(h)

  assert deliver(deps, "evt_1", completed("cs_mock_session_123", "", "sub_1"))
    == Ok(Nil)
  // Same event id, different content: the log says it was already applied.
  assert deliver(
      deps,
      "evt_1",
      completed("cs_mock_session_123", "", "sub_other"),
    )
    == Ok(Nil)

  let assert [active] = subscriptions(h)
  assert subscription.gateway_subscription_id(active) == Some("sub_1")
  assert list.length(table.values(h.tables.events)) == 1
}

pub fn a_failed_event_stays_unprocessed_and_the_retry_applies_it_test() {
  let h = harness()
  add_plan(h, "pro", Some("price_pro"))
  let assert Ok(_) = checkout(h, 1, "pro")
  let deps = webhook_deps(h)
  assert deliver(deps, "evt_1", completed("cs_mock_session_123", "", "sub_1"))
    == Ok(Nil)

  // The database refuses the change once.
  let real = in_memory_plans.subscription_repository(h.tables)
  let broken =
    handle_webhook.Deps(..deps, in_tx: fn(work) {
      work(handle_webhook.Stores(
        subscriptions: SubscriptionRepository(..real, save: fn(_) {
          Error(error.internal("db operation on Subscription failed"))
        }),
        events: in_memory_plans.payment_event_repository(h.tables),
        plans: in_memory_plans.plan_repository(h.tables),
      ))
    })
  let failed_kind =
    PaymentFailed(subscription_ref: Some("sub_1"), failure_reason: None)
  let assert Error(_) = deliver(broken, "evt_2", failed_kind)

  let logged = event(h, "evt_2")
  assert !logged.processed
  assert logged.error == Some("db operation on Subscription failed")
  let assert [still_active] = subscriptions(h)
  assert subscription.status(still_active) == subscription.Active

  // The gateway retries the same event.
  assert deliver(deps, "evt_2", failed_kind) == Ok(Nil)
  let assert [past_due] = subscriptions(h)
  assert subscription.status(past_due) == subscription.PastDue
  assert event(h, "evt_2").processed
  assert event(h, "evt_2").error == None
}

pub fn subscription_updated_syncs_status_and_cancel_at_period_end_test() {
  let h = harness()
  add_plan(h, "pro", Some("price_pro"))
  let assert Ok(_) = checkout(h, 1, "pro")
  let deps = webhook_deps(h)
  let assert Ok(_) =
    deliver(deps, "evt_1", completed("cs_mock_session_123", "", "sub_1"))

  let updated =
    SubscriptionUpdated(
      subscription_ref: Some("sub_1"),
      status: Some(payment_gateway.Trialing),
      cancel_at_period_end: True,
      price_ref: None,
    )
  assert deliver(deps, "evt_2", updated) == Ok(Nil)

  let assert [synced] = subscriptions(h)
  assert subscription.status(synced) == subscription.Trialing
  assert subscription.snapshot(synced).cancel_at_period_end
}

pub fn payments_move_the_subscription_between_active_and_past_due_test() {
  let h = harness()
  add_plan(h, "pro", Some("price_pro"))
  let assert Ok(_) = checkout(h, 1, "pro")
  let deps = webhook_deps(h)
  let assert Ok(_) =
    deliver(deps, "evt_1", completed("cs_mock_session_123", "", "sub_1"))

  let assert Ok(_) =
    deliver(
      deps,
      "evt_2",
      PaymentFailed(
        subscription_ref: Some("sub_1"),
        failure_reason: Some("declined"),
      ),
    )
  let assert [past_due] = subscriptions(h)
  assert subscription.status(past_due) == subscription.PastDue

  let period_end = timestamp.from_unix_seconds(1_800_000_000)
  let paid =
    PaymentSucceeded(
      subscription_ref: Some("sub_1"),
      current_period_start: None,
      current_period_end: Some(period_end),
      amount_cents: Some(4990),
      currency: Some("brl"),
    )
  let assert Ok(_) = deliver(deps, "evt_3", paid)
  let assert [active] = subscriptions(h)
  assert subscription.status(active) == subscription.Active
  assert subscription.snapshot(active).current_period_end == Some(period_end)
}

pub fn unknown_events_and_unknown_subscriptions_are_acknowledged_test() {
  let h = harness()
  let deps = webhook_deps(h)

  assert deliver(deps, "evt_1", Unknown) == Ok(Nil)
  assert deliver(
      deps,
      "evt_2",
      PaymentFailed(subscription_ref: Some("sub_ghost"), failure_reason: None),
    )
    == Ok(Nil)
  assert event(h, "evt_1").processed
  assert event(h, "evt_2").processed
}

pub fn an_event_without_id_is_rejected_test() {
  assert deliver(webhook_deps(harness()), "", Unknown)
    == Error(errors.invalid_gateway_event())
}

// Subscription use cases

fn subscribed(h: Harness) -> Nil {
  add_plan(h, "pro", Some("price_pro"))
  let assert Ok(_) = checkout(h, 1, "pro")
  let assert Ok(_) =
    deliver(
      webhook_deps(h),
      "evt_1",
      completed("cs_mock_session_123", "", "sub_live"),
    )
  Nil
}

pub fn cancel_proceeds_locally_when_the_gateway_refuses_test() {
  let h = harness()
  subscribed(h)
  mock_payment_gateway.fail(
    h.gateway,
    "cancel_subscription",
    "already canceled",
  )

  let deps =
    cancel_subscription.Deps(
      subscriptions: in_memory_plans.subscription_repository(h.tables),
      gateway: mock_payment_gateway.billing(h.gateway),
      log_warning: fn(_) { Nil },
    )
  assert cancel_subscription.execute(deps, UserSubscriptionInput(user_id: 1))
    == Ok(Nil)
  let assert [canceled] = subscriptions(h)
  assert subscription.status(canceled) == subscription.Canceled
}

pub fn status_needs_a_gateway_subscription_test() {
  let h = harness()
  add_plan(h, "pro", Some("price_pro"))
  let assert Ok(_) = checkout(h, 1, "pro")
  let assert [pending] = subscriptions(h)
  // Active locally but never linked to a gateway subscription.
  let assert Ok(_) =
    in_memory_plans.subscription_repository(h.tables).save(
      subscription.activate(pending, None),
    )

  let deps =
    get_subscription_status.Deps(
      subscriptions: in_memory_plans.subscription_repository(h.tables),
      gateway: mock_payment_gateway.billing(h.gateway),
    )
  assert get_subscription_status.execute(
      deps,
      UserSubscriptionInput(user_id: 1),
    )
    == Error(errors.subscription_not_found())
}

pub fn feature_access_requires_an_active_subscription_with_the_feature_test() {
  let h = harness()
  let deps =
    check_feature_access.Deps(
      subscriptions: in_memory_plans.subscription_repository(h.tables),
      plans: in_memory_plans.plan_repository(h.tables),
    )
  let check = fn(feature) {
    check_feature_access.execute(
      deps,
      CheckFeatureAccessInput(user_id: 1, feature:),
    )
  }

  assert check("export") == Error(errors.active_subscription_required())
  subscribed(h)
  assert check("export")
    == Ok(CheckFeatureAccessOutput(subscription_id: 1, plan_slug: "pro"))
  assert check("api") == Error(errors.feature_not_in_plan("api"))
}

// Hardening of the webhook and of the checkout

fn deliver_at(
  deps: handle_webhook.Deps,
  id: String,
  kind: EventKind,
  seconds: Int,
) {
  handle_webhook.execute(
    deps,
    HandleWebhookInput(
      gateway_name: "stripe",
      event: GatewayEvent(
        gateway_event_id: id,
        kind:,
        raw_payload: "{}",
        occurred_at: Some(timestamp.from_unix_seconds(seconds)),
      ),
    ),
  )
}

pub fn an_unpaid_checkout_grants_nothing_test() {
  let h = harness()
  add_plan(h, "pro", Some("price_pro"))
  let assert Ok(_) = checkout(h, 1, "pro")

  let unpaid =
    CheckoutCompleted(
      checkout_session_ref: Some("cs_mock_session_123"),
      customer_ref: None,
      subscription_ref: Some("sub_1"),
      paid: False,
    )
  assert deliver(webhook_deps(h), "evt_1", unpaid) == Ok(Nil)

  let assert [pending] = subscriptions(h)
  assert subscription.status(pending) == subscription.Incomplete
}

pub fn an_event_older_than_the_last_one_applied_changes_nothing_test() {
  let h = harness()
  add_plan(h, "pro", Some("price_pro"))
  let assert Ok(_) = checkout(h, 1, "pro")
  let deps = webhook_deps(h)
  let assert Ok(_) =
    deliver_at(
      deps,
      "evt_1",
      completed("cs_mock_session_123", "", "sub_1"),
      100,
    )

  // Paid at 300, then a failure from 200 arrives late.
  let paid =
    PaymentSucceeded(
      subscription_ref: Some("sub_1"),
      current_period_start: None,
      current_period_end: Some(timestamp.from_unix_seconds(5000)),
      amount_cents: None,
      currency: None,
    )
  let assert Ok(_) = deliver_at(deps, "evt_3", paid, 300)
  let late_failure =
    PaymentFailed(subscription_ref: Some("sub_1"), failure_reason: None)
  assert deliver_at(deps, "evt_2", late_failure, 200) == Ok(Nil)

  let assert [active] = subscriptions(h)
  assert subscription.status(active) == subscription.Active
  assert event(h, "evt_2").processed
}

pub fn a_canceled_subscription_stays_canceled_test() {
  let h = harness()
  subscribed(h)
  let deps = webhook_deps(h)
  let assert Ok(_) =
    deliver(
      deps,
      "evt_2",
      payment_gateway.SubscriptionCanceled(Some("sub_live")),
    )

  let revived =
    SubscriptionUpdated(
      subscription_ref: Some("sub_live"),
      status: Some(payment_gateway.Active),
      cancel_at_period_end: False,
      price_ref: None,
    )
  assert deliver(deps, "evt_3", revived) == Ok(Nil)

  let assert [canceled] = subscriptions(h)
  assert subscription.status(canceled) == subscription.Canceled
}

pub fn a_plan_change_at_the_gateway_moves_the_subscription_test() {
  let h = harness()
  subscribed(h)
  let basic = add_plan(h, "basic", Some("price_basic"))

  let changed =
    SubscriptionUpdated(
      subscription_ref: Some("sub_live"),
      status: Some(payment_gateway.Active),
      cancel_at_period_end: False,
      price_ref: Some("price_basic"),
    )
  assert deliver(webhook_deps(h), "evt_2", changed) == Ok(Nil)

  let assert [moved] = subscriptions(h)
  assert subscription.plan_id(moved) == basic
}

pub fn a_second_paid_checkout_is_canceled_at_the_gateway_test() {
  let h = harness()
  add_plan(h, "pro", Some("price_pro"))
  mock_payment_gateway.set_next_checkout_session_id(h.gateway, "cs_a")
  let assert Ok(_) = checkout(h, 1, "pro")
  mock_payment_gateway.set_next_checkout_session_id(h.gateway, "cs_b")
  let assert Ok(_) = checkout(h, 1, "pro")
  let deps = webhook_deps(h)

  let assert Ok(_) = deliver(deps, "evt_1", completed("cs_a", "", "sub_a"))
  assert deliver(deps, "evt_2", completed("cs_b", "", "sub_b")) == Ok(Nil)

  let assert [first, second] = subscriptions(h)
  assert subscription.status(first) == subscription.Active
  assert subscription.status(second) == subscription.Canceled
  assert list.contains(
    mock_payment_gateway.calls(h.gateway),
    mock_payment_gateway.CancelSubscription("sub_b"),
  )
}

pub fn an_inactive_plan_cannot_be_bought_test() {
  let h = harness()
  let id = add_plan(h, "old", Some("price_old"))
  let plans = in_memory_plans.plan_repository(h.tables)
  let assert Ok(found) = plans.get_by_id(id)
  let assert Ok(_) = plans.save(plan.deactivate(found))

  assert checkout(h, 1, "old") == Error(errors.plan_not_found())
  assert mock_payment_gateway.calls(h.gateway) == []
}

pub fn the_gateway_returns_users_only_to_allowed_urls_test() {
  let h = harness()
  add_plan(h, "pro", Some("price_pro"))
  let result =
    subscribe.execute(
      subscribe_deps(h),
      SubscribeInput(
        user_id: 1,
        plan_slug: "pro",
        success_url: "https://evil.example/ok",
        cancel_url: "http://x/c",
      ),
    )
  assert result == Error(errors.return_url_not_allowed())
  assert mock_payment_gateway.calls(h.gateway) == []
}

pub fn gateway_creations_carry_idempotency_keys_test() {
  let h = harness()
  add_plan(h, "pro", Some("price_pro"))
  let assert Ok(_) = checkout(h, 1, "pro")

  let assert [
    mock_payment_gateway.CreateCustomer(customer),
    mock_payment_gateway.CreateCheckoutSession(session),
  ] = mock_payment_gateway.calls(h.gateway)
  assert customer.idempotency_key == "customer-1"
  assert string.starts_with(session.idempotency_key, "checkout-1-")
}

pub fn stale_checkouts_expire_test() {
  let h = harness()
  add_plan(h, "pro", Some("price_pro"))
  let assert Ok(_) = checkout(h, 1, "pro")
  let repository = in_memory_plans.subscription_repository(h.tables)

  let an_hour_ago = timestamp.add(timestamp.system_time(), duration.hours(-1))
  assert repository.expire_incomplete_before(an_hour_ago) == Ok(0)
  let in_an_hour = timestamp.add(timestamp.system_time(), duration.hours(1))
  assert repository.expire_incomplete_before(in_an_hour) == Ok(1)
  let assert [expired] = subscriptions(h)
  assert subscription.status(expired) == subscription.Expired
}

pub fn the_mock_remembers_a_bounded_number_of_calls_test() {
  let h = harness()
  let billing = mock_payment_gateway.billing(h.gateway)
  list.repeat(Nil, mock_payment_gateway.max_recorded_calls + 20)
  |> list.each(fn(_) {
    let _ = billing.cancel_subscription("sub")
    Nil
  })
  assert list.length(mock_payment_gateway.calls(h.gateway))
    == mock_payment_gateway.max_recorded_calls
}
