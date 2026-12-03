import gleam/dynamic/decode
import gleam/http
import gleam/json.{type Json}
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import gleam/time/timestamp
import modules/payments/infra/mock/mock_payment_gateway
import modules/plans/contract/payment_gateway.{StatusSnapshot}
import modules/plans/domain/subscription
import modules/plans/infra/http/feature_gate
import modules/plans/infra/http/plan_presenter
import modules/users/domain/user.{type User}
import shared/infra/http/auth
import shared/infra/http/response
import support/table
import support/test_app.{type TestApp, as_user, field, seed_user, send}
import wisp.{type Response}
import wisp/simulate

fn post(path: String, body: Json) {
  simulate.request(http.Post, path) |> simulate.json_body(body)
}

fn create_plan(app: TestApp, admin: User, fields: List(#(String, Json))) {
  let defaults = [
    #("name", json.string("Pro")),
    #("slug", json.string("pro")),
    #("price_cents", json.int(4990)),
    #("billing_interval", json.string("monthly")),
  ]
  let body =
    list.fold(fields, defaults, fn(all, field) {
      list.key_set(all, field.0, field.1)
    })
  post("/api/plans", json.object(body)) |> as_user(admin) |> send(app, _)
}

fn checkout(app: TestApp, u: User, slug: String) -> Response {
  post(
    "/api/subscriptions/checkout",
    json.object([
      #("plan_slug", json.string(slug)),
      #("success_url", json.string("http://x/s")),
      #("cancel_url", json.string("http://x/c")),
    ]),
  )
  |> as_user(u)
  |> send(app, _)
}

/// The admin of the app (seeded on first use).
fn admin(app: TestApp) -> User {
  case app.users.get_by_email("admin@example.com") {
    Ok(existing) -> existing
    Error(_) -> seed_user(app, "Admin", "admin@example.com", True)
  }
}

fn body_list(response: Response, key: String) -> List(String) {
  let assert Ok(values) =
    json.parse(
      simulate.read_body(response),
      decode.list(decode.at([key], decode.string)),
    )
  values
}

/// A user with an active subscription (gateway reference "sub_live") to "pro".
fn subscribed(app: TestApp) -> User {
  let ana = seed_user(app, "Ana", "ana@example.com", False)
  let assert 201 =
    create_plan(app, admin(app), [
      #("gateway_price_id", json.string("price_pro")),
      #("features", json.object([#("export", json.bool(True))])),
    ]).status
  let assert 200 = checkout(app, ana, "pro").status
  let assert [pending] = table.values(app.plans.subscriptions)
  table.put(
    app.plans.subscriptions,
    "1",
    subscription.activate(pending, Some("sub_live")),
  )
  ana
}

// Plan catalog

pub fn an_admin_creates_a_plan_for_the_active_gateway_test() {
  let app = test_app.new()
  let response =
    create_plan(app, admin(app), [
      #("features", json.object([#("export", json.bool(True))])),
    ])

  assert response.status == 201
  assert field(response, "slug") == "pro"
  assert field(response, "currency") == "BRL"
  assert field(response, "billing_interval") == "monthly"
  assert field(response, "gateway_name") == "stripe"
  let assert Ok(True) =
    json.parse(
      simulate.read_body(response),
      decode.at(["features", "export"], decode.bool),
    )
}

pub fn writes_are_administrative_test() {
  let app = test_app.new()
  let ana = seed_user(app, "Ana", "ana@example.com", False)
  let body = json.object([#("name", json.string("X"))])

  let anonymous = post("/api/plans", body) |> send(app, _)
  let user = post("/api/plans", body) |> as_user(ana) |> send(app, _)
  let update =
    simulate.request(http.Put, "/api/plans/1")
    |> simulate.json_body(body)
    |> as_user(ana)
    |> send(app, _)
  let remove = simulate.request(http.Delete, "/api/plans/1") |> send(app, _)

  assert [anonymous.status, user.status, update.status, remove.status]
    == [401, 403, 403, 401]
}

pub fn a_duplicate_slug_is_a_conflict_test() {
  let app = test_app.new()
  let root = admin(app)
  assert create_plan(app, root, []).status == 201

  let duplicate = create_plan(app, root, [])
  assert duplicate.status == 409
  assert field(duplicate, "error") == "Conflict"
  assert field(duplicate, "message") == "Plan already exists"
}

pub fn creation_is_validated_by_the_domain_test() {
  let app = test_app.new()
  let root = admin(app)

  let interval =
    create_plan(app, root, [#("billing_interval", json.string("weekly"))])
  assert interval.status == 400
  assert field(interval, "message")
    == "billing_interval must be monthly, yearly, or lifetime"

  let features =
    create_plan(app, root, [#("features", json.array([1], json.int))])
  assert features.status == 400
  assert field(features, "message") == "features must be a JSON object"

  let wrong_type = create_plan(app, root, [#("price_cents", json.string("10"))])
  assert wrong_type.status == 422
}

pub fn the_public_list_has_the_active_plans_in_catalog_order_test() {
  let app = test_app.new()
  let root = admin(app)
  let assert 201 =
    create_plan(app, root, [
      #("slug", json.string("pro")),
      #("sort_order", json.int(2)),
    ]).status
  let assert 201 =
    create_plan(app, root, [
      #("slug", json.string("basic")),
      #("sort_order", json.int(1)),
    ]).status
  let assert 201 =
    create_plan(app, root, [
      #("slug", json.string("legacy")),
      #("sort_order", json.int(0)),
    ]).status

  let removed =
    simulate.request(http.Delete, "/api/plans/3")
    |> as_user(root)
    |> send(app, _)
  assert removed.status == 204

  let response = simulate.request(http.Get, "/api/plans") |> send(app, _)
  assert response.status == 200
  assert body_list(response, "slug") == ["basic", "pro"]
}

pub fn get_by_slug_test() {
  let app = test_app.new()
  let assert 201 = create_plan(app, admin(app), []).status

  let found = simulate.request(http.Get, "/api/plans/pro") |> send(app, _)
  assert found.status == 200
  assert field(found, "name") == "Pro"

  let missing = simulate.request(http.Get, "/api/plans/nope") |> send(app, _)
  assert missing.status == 404
  assert field(missing, "message") == "Plan not found"
}

pub fn updates_follow_the_creation_rules_test() {
  let app = test_app.new()
  let root = admin(app)
  let assert 201 = create_plan(app, root, []).status
  let update = fn(fields, id) {
    simulate.request(http.Put, "/api/plans/" <> id)
    |> simulate.json_body(json.object(fields))
    |> as_user(root)
    |> send(app, _)
  }

  assert update([#("name", json.string(""))], "1").status == 400
  assert update([#("billing_interval", json.string("weekly"))], "1").status
    == 400
  assert update([#("name", json.string("Basic Plus"))], "42").status == 404
  assert update([#("name", json.string("Basic Plus"))], "abc").status == 422

  let changed =
    update(
      [#("name", json.string("Basic Plus")), #("active", json.bool(False))],
      "1",
    )
  assert changed.status == 200
  assert field(changed, "name") == "Basic Plus"
  assert field(changed, "slug") == "pro"
}

// Checkout

pub fn checkout_returns_the_session_and_records_a_pending_subscription_test() {
  let app = test_app.new()
  let ana = seed_user(app, "Ana", "ana@example.com", False)
  let assert 201 =
    create_plan(app, admin(app), [
      #("gateway_price_id", json.string("price_pro")),
    ]).status

  let response = checkout(app, ana, "pro")

  assert response.status == 200
  assert field(response, "session_id") == "cs_mock_session_123"
  assert field(response, "session_url")
    == "https://checkout.example.com/mock/cs_mock_session_123"
  let checkouts =
    list.filter_map(mock_payment_gateway.calls(app.gateway), fn(call) {
      case call {
        mock_payment_gateway.CreateCheckoutSession(input) -> Ok(input)
        _ -> Error(Nil)
      }
    })
  let assert [input] = checkouts
  assert input
    == payment_gateway.CreateCheckoutInput(
      customer_id: "cus_mock_ana@example.com",
      price_id: "price_pro",
      success_url: "http://x/s",
      cancel_url: "http://x/c",
      idempotency_key: input.idempotency_key,
    )
  assert string.starts_with(input.idempotency_key, "checkout-")
  let assert [pending] = table.values(app.plans.subscriptions)
  let s = subscription.snapshot(pending)
  assert s.status == subscription.Incomplete
  assert s.gateway_name == "stripe"
  assert s.gateway_customer_id == Some("cus_mock_ana@example.com")
  assert s.checkout_session_id == Some("cs_mock_session_123")
}

pub fn checkout_rejects_unsellable_and_unknown_plans_and_subscribed_users_test() {
  let app = test_app.new()
  let root = admin(app)
  let assert 201 =
    create_plan(app, root, [#("slug", json.string("free"))]).status

  let ana = subscribed(app)
  let entitled = checkout(app, ana, "free")
  assert entitled.status == 400
  assert field(entitled, "message") == "user already has an active subscription"

  let bob = seed_user(app, "Bob", "bob@example.com", False)
  assert field(checkout(app, bob, "free"), "message")
    == "plan has no gateway price configured"
  assert checkout(app, bob, "nope").status == 404
}

pub fn checkout_requires_authentication_test() {
  let response =
    post("/api/subscriptions/checkout", json.object([]))
    |> send(test_app.new(), _)
  assert response.status == 401
}

// The authenticated user's subscription

pub fn get_my_subscription_returns_it_with_its_plan_test() {
  let app = test_app.new()
  let ana = subscribed(app)

  let response =
    simulate.request(http.Get, "/api/subscriptions/me")
    |> as_user(ana)
    |> send(app, _)

  assert response.status == 200
  assert field(response, "status") == "active"
  assert field(response, "gateway_subscription_id") == "sub_live"
  assert test_app.at(response, ["plan", "slug"]) == "pro"
}

pub fn without_an_active_subscription_it_is_not_found_test() {
  let app = test_app.new()
  let ana = seed_user(app, "Ana", "ana@example.com", False)
  let response =
    simulate.request(http.Get, "/api/subscriptions/me")
    |> as_user(ana)
    |> send(app, _)

  assert response.status == 404
  assert field(response, "message") == "Active subscription not found"
}

pub fn cancel_cancels_at_the_gateway_and_locally_test() {
  let app = test_app.new()
  let ana = subscribed(app)

  let response =
    simulate.request(http.Post, "/api/subscriptions/cancel")
    |> as_user(ana)
    |> send(app, _)

  assert response.status == 200
  assert field(response, "message") == "subscription canceled"
  assert list.contains(
    mock_payment_gateway.calls(app.gateway),
    mock_payment_gateway.CancelSubscription("sub_live"),
  )
  let assert [canceled] = table.values(app.plans.subscriptions)
  assert subscription.status(canceled) == subscription.Canceled
  assert option.is_some(subscription.snapshot(canceled).canceled_at)

  let after =
    simulate.request(http.Get, "/api/subscriptions/me")
    |> as_user(ana)
    |> send(app, _)
  assert after.status == 404
}

pub fn status_comes_live_from_the_gateway_test() {
  let app = test_app.new()
  let ana = subscribed(app)
  mock_payment_gateway.set_subscription_status(
    app.gateway,
    StatusSnapshot(
      status: Some(payment_gateway.Active),
      current_period_start: Some(timestamp.from_unix_seconds(1_767_225_600)),
      current_period_end: Some(timestamp.from_unix_seconds(1_769_904_000)),
      cancel_at_period_end: True,
    ),
  )

  let response =
    simulate.request(http.Get, "/api/subscriptions/me/status")
    |> as_user(ana)
    |> send(app, _)

  assert response.status == 200
  assert simulate.read_body(response)
    == "{\"status\":\"active\",\"current_period_start\":\"2026-01-01T00:00:00Z\",\"current_period_end\":\"2026-02-01T00:00:00Z\",\"cancel_at_period_end\":true}"
  assert list.contains(
    mock_payment_gateway.calls(app.gateway),
    mock_payment_gateway.GetSubscriptionStatus("sub_live"),
  )
}

pub fn payment_method_test() {
  let app = test_app.new()
  let ana = subscribed(app)
  let update = fn(u, id) {
    post(
      "/api/subscriptions/me/payment-method",
      json.object([#("payment_method_id", json.string(id))]),
    )
    |> as_user(u)
    |> send(app, _)
  }

  let ok = update(ana, "pm_1")
  assert ok.status == 200
  assert field(ok, "message") == "payment method updated"
  assert list.contains(
    mock_payment_gateway.calls(app.gateway),
    mock_payment_gateway.UpdatePaymentMethod(
      payment_gateway.UpdatePaymentMethodInput(
        customer_id: "cus_mock_ana@example.com",
        payment_method_id: "pm_1",
      ),
    ),
  )
  assert update(ana, "").status == 400
  let other = seed_user(app, "Bob", "bob@example.com", False)
  assert update(other, "pm_1").status == 404
}

pub fn billing_portal_test() {
  let app = test_app.new()
  let ana = subscribed(app)
  let portal = fn(req, url) {
    post(
      "/api/subscriptions/me/portal",
      json.object([#("return_url", json.string(url))]),
    )
    |> req
    |> send(app, _)
  }

  let ok = portal(as_user(_, ana), "https://app/return")
  assert ok.status == 200
  assert field(ok, "url") == "https://billing.example.com/mock/portal"
  assert portal(as_user(_, ana), "").status == 400
  assert portal(fn(req) { req }, "x").status == 401
}

pub fn the_gateway_sends_users_back_only_to_allowed_origins_test() {
  let app = test_app.new()
  let ana = subscribed(app)
  let portal =
    post(
      "/api/subscriptions/me/portal",
      json.object([#("return_url", json.string("https://evil.example/x"))]),
    )
    |> as_user(ana)
    |> send(app, _)
  assert portal.status == 400

  let bob = seed_user(app, "Bob", "bob@example.com", False)
  let checkout =
    post(
      "/api/subscriptions/checkout",
      json.object([
        #("plan_slug", json.string("pro")),
        #("success_url", json.string("https://evil.example/ok")),
        #("cancel_url", json.string("http://x/c")),
      ]),
    )
    |> as_user(bob)
    |> send(app, _)
  assert checkout.status == 400
  assert !list.any(mock_payment_gateway.calls(app.gateway), fn(call) {
    case call {
      mock_payment_gateway.CreateCheckoutSession(input) ->
        input.success_url == "https://evil.example/ok"
      _ -> False
    }
  })
}

pub fn refund_is_administrative_test() {
  let app = test_app.new()
  let ana = subscribed(app)
  let root = admin(app)
  let refund = fn(u, charge, id) {
    post(
      "/api/subscriptions/" <> id <> "/refund",
      json.object([#("charge_id", json.string(charge))]),
    )
    |> as_user(u)
    |> send(app, _)
  }

  mock_payment_gateway.set_charge_customer(
    app.gateway,
    "cus_mock_ana@example.com",
  )
  let ok = refund(root, "ch_1", "1")
  assert ok.status == 200
  assert simulate.read_body(ok)
    == "{\"refund_id\":\"re_mock_123\",\"status\":\"succeeded\"}"
  assert refund(ana, "ch_1", "1").status == 403
  assert refund(root, "", "1").status == 400
  assert refund(root, "ch_1", "42").status == 404
}

pub fn a_refund_needs_a_charge_of_the_subscription_customer_test() {
  let app = test_app.new()
  let _ = subscribed(app)
  let root = admin(app)
  mock_payment_gateway.set_charge_customer(app.gateway, "cus_someone_else")

  let response =
    post(
      "/api/subscriptions/1/refund",
      json.object([#("charge_id", json.string("ch_other"))]),
    )
    |> as_user(root)
    |> send(app, _)

  assert response.status == 400
  assert !list.any(mock_payment_gateway.calls(app.gateway), fn(call) {
    case call {
      mock_payment_gateway.RefundPayment(_) -> True
      _ -> False
    }
  })
}

pub fn a_gateway_failure_is_a_500_with_a_safe_message_test() {
  let app = test_app.new()
  let ana = subscribed(app)
  mock_payment_gateway.fail(
    app.gateway,
    "create_billing_portal_session",
    "stripe secret leaked here",
  )

  let response =
    post(
      "/api/subscriptions/me/portal",
      json.object([#("return_url", json.string("https://app/return"))]),
    )
    |> as_user(ana)
    |> send(app, _)

  assert response.status == 500
  assert simulate.read_body(response)
    == "{\"status\":500,\"error\":\"Internal Server Error\",\"message\":\"failed to create billing portal session\"}"
}

// Feature gate, on a route the app defines itself

fn reports(app: TestApp, feature: String, req) -> Response {
  use principal <- auth.require_principal(req, app.ctx.authenticator)
  use access <- feature_gate.require_feature(
    app.ctx.feature_gate,
    principal,
    feature,
  )
  response.json(plan_presenter.feature_access(access), 200)
}

pub fn the_feature_gate_lets_through_only_plans_with_the_feature_test() {
  let app = test_app.new()
  let ana = seed_user(app, "Ana", "ana@example.com", False)
  let export = fn(u) {
    reports(app, "export", simulate.request(http.Get, "/reports") |> as_user(u))
  }

  let before = export(ana)
  assert before.status == 403
  assert field(before, "message") == "active subscription required"

  let ana = subscribed_as(app, ana)
  let granted = export(ana)
  assert granted.status == 200
  assert simulate.read_body(granted)
    == "{\"subscription_id\":1,\"plan_slug\":\"pro\"}"

  let api =
    reports(app, "api", simulate.request(http.Get, "/reports") |> as_user(ana))
  assert api.status == 403
  assert field(api, "message") == "plan does not include feature: api"

  assert reports(app, "export", simulate.request(http.Get, "/reports")).status
    == 401
}

fn subscribed_as(app: TestApp, u: User) -> User {
  let assert 201 =
    create_plan(app, admin(app), [
      #("gateway_price_id", json.string("price_pro")),
      #("features", json.object([#("export", json.bool(True))])),
    ]).status
  let assert 200 = checkout(app, u, "pro").status
  let assert [pending] = table.values(app.plans.subscriptions)
  table.put(app.plans.subscriptions, "1", subscription.activate(pending, None))
  u
}
