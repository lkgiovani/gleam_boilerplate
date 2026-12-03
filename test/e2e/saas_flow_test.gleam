import gleam/http
import gleam/json
import gleam/option.{Some}
import gleam/string
import modules/payments/infra/mock/mock_payment_gateway
import modules/plans/contract/payment_gateway.{CheckoutCompleted, GatewayEvent}
import modules/users/domain/user.{UserSnapshot}
import support/auth_fakes
import support/test_app.{type TestApp, at, bearer, field, send}
import wisp.{type Request}
import wisp/simulate

fn post(path: String, body: List(#(String, json.Json))) -> Request {
  simulate.request(http.Post, path) |> simulate.json_body(json.object(body))
}

fn login(app: TestApp, email: String) -> String {
  let response =
    post("/auth/login", [
      #("email", json.string(email)),
      #("password", json.string("secret123")),
    ])
    |> send(app, _)
  let assert 200 = response.status
  at(response, ["token_pair", "access_token"])
}

fn register(app: TestApp, name: String, email: String) {
  post("/auth/register", [
    #("name", json.string(name)),
    #("email", json.string(email)),
    #("password", json.string("secret123")),
  ])
  |> simulate.header("x-device-id", "laptop")
  |> send(app, _)
}

/// Confirms the address with the emailed token: the page of the link submits
/// it with a POST.
fn confirm(app: TestApp, email: String) -> wisp.Response {
  let token = auth_fakes.last_token(app.outbox, "confirmation", email)
  post("/auth/confirm-email", [#("token", json.string(token))]) |> send(app, _)
}

pub fn register_confirm_plan_checkout_webhook_subscribed_logout_test() {
  let app = test_app.new()

  // 1. Sign up: account + confirmation email, no session yet.
  let registered = register(app, "Ada", "ada@example.com")
  assert registered.status == 201

  // 2. Confirm the email with the token that was sent.
  let confirmed = confirm(app, "ada@example.com")
  assert confirmed.status == 200

  // 3. Sign in.
  let ada = login(app, "ada@example.com")
  let me =
    simulate.request(http.Get, "/api/users/me") |> bearer(ada) |> send(app, _)
  assert field(me, "email") == "ada@example.com"
  assert simulate.read_body(me) |> contains("\"email_verified\":true")

  // 4. An administrator (promoted in the database: there is no API for that)
  // creates a paid plan.
  let assert 201 = register(app, "Root", "root@example.com").status
  let assert 200 = confirm(app, "root@example.com").status
  let assert Ok(root_user) = app.users.get_by_email("root@example.com")
  let assert Ok(_) =
    app.users.save(
      root_user,
      user.restore(UserSnapshot(..user.snapshot(root_user), admin: True)),
    )
  let root = login(app, "root@example.com")

  let plan_body = [
    #("name", json.string("Pro")),
    #("slug", json.string("pro")),
    #("price_cents", json.int(2990)),
    #("billing_interval", json.string("monthly")),
    #("features", json.object([#("reports", json.bool(True))])),
    #("gateway_price_id", json.string("price_pro")),
  ]
  let forbidden = post("/api/plans", plan_body) |> bearer(ada) |> send(app, _)
  assert forbidden.status == 403
  let plan = post("/api/plans", plan_body) |> bearer(root) |> send(app, _)
  assert plan.status == 201

  // 5. Ada opens a checkout; the subscription waits for the gateway.
  mock_payment_gateway.set_next_checkout_session_id(app.gateway, "cs_ada")
  let checkout =
    post("/api/subscriptions/checkout", [
      #("plan_slug", json.string("pro")),
      #("success_url", json.string("https://app/ok")),
      #("cancel_url", json.string("https://app/cancel")),
    ])
    |> bearer(ada)
    |> send(app, _)
  assert checkout.status == 200
  assert field(checkout, "session_id") == "cs_ada"

  let pending =
    simulate.request(http.Get, "/api/subscriptions/me")
    |> bearer(ada)
    |> send(app, _)
  assert pending.status == 404

  // 6. The gateway confirms the payment through the webhook.
  mock_payment_gateway.set_next_event(
    app.gateway,
    GatewayEvent(
      gateway_event_id: "evt_1",
      kind: CheckoutCompleted(
        checkout_session_ref: Some("cs_ada"),
        customer_ref: Some("cus_mock_ada@example.com"),
        subscription_ref: Some("sub_ada"),
        paid: True,
      ),
      raw_payload: "{\"id\":\"evt_1\"}",
      occurred_at: option.None,
    ),
  )
  let webhook =
    simulate.request(http.Post, "/api/webhooks/stripe")
    |> simulate.header("mock-signature", "signed")
    |> simulate.string_body("{\"id\":\"evt_1\"}")
    |> send(app, _)
  assert webhook.status == 200

  let subscription =
    simulate.request(http.Get, "/api/subscriptions/me")
    |> bearer(ada)
    |> send(app, _)
  assert subscription.status == 200
  assert field(subscription, "status") == "active"
  assert field(subscription, "gateway_subscription_id") == "sub_ada"
  assert at(subscription, ["plan", "slug"]) == "pro"

  // 7. Logging out revokes the access token immediately (blacklist).
  let logout =
    simulate.request(http.Post, "/auth/logout") |> bearer(ada) |> send(app, _)
  assert logout.status == 200
  let revoked =
    simulate.request(http.Get, "/api/users/me") |> bearer(ada) |> send(app, _)
  assert revoked.status == 401
  assert field(revoked, "message") == "token has been revoked"
}

fn contains(haystack: String, needle: String) -> Bool {
  string.contains(haystack, needle)
}
