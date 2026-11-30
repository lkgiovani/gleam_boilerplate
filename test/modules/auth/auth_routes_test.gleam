import gleam/dynamic/decode
import gleam/http
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{None}
import gleam/string
import gleam/time/timestamp
import modules/security/domain/suspicious_activity
import modules/security/domain/user_security_block
import support/auth_fakes
import support/in_memory_security_repository
import support/table
import support/test_app.{type TestApp, at, bearer, field, send}
import wisp.{type Response}
import wisp/simulate

const password = "s3cret-password"

fn post(path: String, body: List(#(String, String))) -> wisp.Request {
  simulate.request(http.Post, path)
  |> simulate.json_body(
    json.object(list.map(body, fn(pair) { #(pair.0, json.string(pair.1)) })),
  )
}

fn register(app: TestApp, email: String) -> Response {
  post("/auth/register", [
    #("name", "Ana"),
    #("email", email),
    #("password", password),
  ])
  |> send(app, _)
}

fn login(app: TestApp, email: String, password: String) -> Response {
  post("/auth/login", [#("email", email), #("password", password)])
  |> send(app, _)
}

fn access_token(response: Response) -> String {
  at(response, ["token_pair", "access_token"])
}

fn refresh_token(response: Response) -> String {
  at(response, ["token_pair", "refresh_token"])
}

fn refresh(app: TestApp, token: String) -> Response {
  post("/auth/refresh", [#("refresh_token", token)]) |> send(app, _)
}

fn me(app: TestApp, token: String) -> Response {
  simulate.request(http.Get, "/api/users/me") |> bearer(token) |> send(app, _)
}

fn set_cookies(response: Response) -> List(String) {
  response.headers
  |> list.filter(fn(header) { header.0 == "set-cookie" })
  |> list.map(fn(header) { header.1 })
}

pub fn register_opens_a_session_and_sends_the_confirmation_test() {
  let app = test_app.new()
  let response = register(app, "ana@example.com")

  assert response.status == 201
  assert at(response, ["user", "email"]) == "ana@example.com"
  assert me(app, access_token(response)).status == 200
  assert string.length(auth_fakes.last_token(
      app.outbox,
      "confirmation",
      "ana@example.com",
    ))
    == 64
}

pub fn register_validates_the_input_test() {
  let app = test_app.new()

  let missing = post("/auth/register", [#("email", "a@b.com")]) |> send(app, _)
  assert missing.status == 400
  assert field(missing, "message") == "Name, email and password are required"

  let short =
    post("/auth/register", [
      #("name", "Ana"),
      #("email", "a@b.com"),
      #("password", "short"),
    ])
    |> send(app, _)
  assert short.status == 400
  assert field(short, "message") == "Password must be at least 8 characters"
}

pub fn register_rejects_a_taken_email_test() {
  let app = test_app.new()
  let _ = register(app, "ana@example.com")
  let response = register(app, "ana@example.com")

  assert response.status == 409
  assert field(response, "message") == "email ana@example.com already in use"
}

pub fn login_returns_a_token_pair_test() {
  let app = test_app.new()
  let _ = register(app, "ana@example.com")
  let response = login(app, "ana@example.com", password)

  assert response.status == 200
  assert at(response, ["user", "name"]) == "Ana"
  assert me(app, access_token(response)).status == 200
}

pub fn login_with_wrong_credentials_is_unauthorized_test() {
  let app = test_app.new()
  let _ = register(app, "ana@example.com")

  let wrong = login(app, "ana@example.com", "wrong-password")
  assert wrong.status == 401
  assert field(wrong, "message") == "invalid credentials"

  let missing = login(app, "ana@example.com", "")
  assert missing.status == 400
}

pub fn blocked_accounts_cannot_log_in_test() {
  let app = test_app.new()
  let registered = register(app, "ana@example.com")
  let assert Ok(user_id) = int.parse(at_int(registered, ["user", "id"]))
  let assert Ok(_) =
    in_memory_security_repository.new(app.security).block_user(
      user_security_block.create(
        user_id:,
        reason: "too many failed attempts",
        suspicious_activity_count: 3,
        blocked_at: timestamp.system_time(),
        blocked_until: None,
      ),
    )

  let response = login(app, "ana@example.com", password)
  assert response.status == 403
  assert field(response, "message")
    == "account blocked: too many failed attempts"
  assert me(app, access_token(registered)).status == 403
}

pub fn refresh_rotates_the_pair_test() {
  let app = test_app.new()
  let session = register(app, "ana@example.com")
  let response = refresh(app, refresh_token(session))

  assert response.status == 200
  assert refresh_token(response) != refresh_token(session)
  assert me(app, access_token(response)).status == 200
}

pub fn replaying_a_refresh_token_revokes_the_family_test() {
  let app = test_app.new()
  let session = register(app, "ana@example.com")
  let rotated = refresh(app, refresh_token(session))

  let replay = refresh(app, refresh_token(session))
  assert replay.status == 401
  assert field(replay, "message") == "token reuse detected"

  let successor = refresh(app, refresh_token(rotated))
  assert successor.status == 401
  assert field(successor, "message") == "refresh token has been revoked"

  let assert [activity] = table.values(app.security.activities)
  assert activity.severity == suspicious_activity.Critical
  assert activity.activity_type == suspicious_activity.UnauthorizedAccess
  assert activity.endpoint == "auth.refresh_token"
}

pub fn refresh_rejects_garbage_and_unknown_tokens_test() {
  let app = test_app.new()

  assert field(refresh(app, "garbage"), "message") == "invalid refresh token"
  let empty = send(app, simulate.request(http.Post, "/auth/refresh"))
  assert empty.status == 400
  assert field(empty, "message") == "Refresh token is required"
}

pub fn logout_revokes_the_access_and_refresh_tokens_test() {
  let app = test_app.new()
  let session = register(app, "ana@example.com")

  let response =
    simulate.request(http.Post, "/auth/logout")
    |> bearer(access_token(session))
    |> send(app, _)
  assert response.status == 200
  assert field(response, "message") == "logged out successfully"

  let after = me(app, access_token(session))
  assert after.status == 401
  assert field(after, "message") == "token has been revoked"
  assert refresh(app, refresh_token(session)).status == 401
}

pub fn logout_requires_authentication_test() {
  let app = test_app.new()
  assert send(app, simulate.request(http.Post, "/auth/logout")).status == 401
}

pub fn confirm_email_with_the_emailed_link_test() {
  let app = test_app.new()
  let _ = register(app, "ana@example.com")
  let token =
    auth_fakes.last_token(app.outbox, "confirmation", "ana@example.com")

  let response =
    send(app, simulate.request(http.Get, "/auth/confirm-email?token=" <> token))
  assert response.status == 200
  assert field(response, "message") == "email confirmed"

  let session = login(app, "ana@example.com", password)
  assert string.contains(simulate.read_body(session), "\"email_verified\":true")

  let again = post("/auth/confirm-email", [#("token", token)]) |> send(app, _)
  assert again.status == 409
  assert field(again, "message") == "Token already used"
}

pub fn confirm_email_with_an_unknown_token_is_not_found_test() {
  let app = test_app.new()
  let response =
    post("/auth/confirm-email", [#("token", "nope")]) |> send(app, _)

  assert response.status == 404
  assert field(response, "message") == "Invalid or expired token"
}

pub fn forgot_password_does_not_reveal_unknown_emails_test() {
  let app = test_app.new()
  let response =
    post("/auth/forgot-password", [#("email", "nobody@example.com")])
    |> send(app, _)

  assert response.status == 200
  assert field(response, "message")
    == "if the email exists, a reset link has been sent"
  assert table.values(app.outbox) == []
}

pub fn reset_password_with_the_emailed_token_test() {
  let app = test_app.new()
  let _ = register(app, "ana@example.com")
  let _ =
    post("/auth/forgot-password", [#("email", "ana@example.com")])
    |> send(app, _)
  let token =
    auth_fakes.last_token(app.outbox, "reset_password", "ana@example.com")

  let reset =
    post("/auth/reset-password", [
      #("token", token),
      #("new_password", "brand-new-password"),
    ])
    |> send(app, _)
  assert reset.status == 200

  assert login(app, "ana@example.com", "brand-new-password").status == 200
  assert login(app, "ana@example.com", password).status == 401
}

pub fn a_rejected_new_password_keeps_the_reset_token_usable_test() {
  let app = test_app.new()
  let _ = register(app, "ana@example.com")
  let _ =
    post("/auth/forgot-password", [#("email", "ana@example.com")])
    |> send(app, _)
  let token =
    auth_fakes.last_token(app.outbox, "reset_password", "ana@example.com")

  let rejected =
    post("/auth/reset-password", [#("token", token), #("new_password", "short")])
    |> send(app, _)
  assert rejected.status == 400

  let accepted =
    post("/auth/reset-password", [
      #("token", token),
      #("new_password", "long-enough-password"),
    ])
    |> send(app, _)
  assert accepted.status == 200
}

pub fn change_password_checks_the_current_one_test() {
  let app = test_app.new()
  let session = register(app, "ana@example.com")
  let change = fn(current, next) {
    simulate.request(http.Put, "/auth/change-password")
    |> simulate.json_body(
      json.object([
        #("current_password", json.string(current)),
        #("new_password", json.string(next)),
      ]),
    )
    |> bearer(access_token(session))
    |> send(app, _)
  }

  let wrong = change("wrong-password", "another-password")
  assert wrong.status == 401
  assert field(wrong, "message") == "Current password is incorrect"

  assert change(password, "another-password").status == 200
  assert login(app, "ana@example.com", "another-password").status == 200
}

pub fn cookie_mode_delivers_tokens_in_http_only_cookies_test() {
  let app = test_app.new()
  let _ = register(app, "ana@example.com")
  let response =
    post("/auth/login", [#("email", "ana@example.com"), #("password", password)])
    |> simulate.header("x-auth-mode", "cookie")
    |> send(app, _)

  assert response.status == 200
  assert !string.contains(simulate.read_body(response), "token_pair")

  let assert [access, refresh] =
    set_cookies(response) |> list.sort(string.compare)
  assert string.starts_with(access, "access_token=")
  assert string.contains(access, "HttpOnly")
  assert string.starts_with(refresh, "refresh_token=")
  assert string.contains(refresh, "Path=/auth/refresh")

  let assert Ok(#(_, raw)) = string.split_once(refresh, "=")
  let assert Ok(#(value, _)) = string.split_once(raw, ";")
  let rotated =
    simulate.request(http.Post, "/auth/refresh")
    |> simulate.header("x-auth-mode", "cookie")
    |> simulate.header("cookie", "refresh_token=" <> value)
    |> send(app, _)
  assert rotated.status == 200
  assert field(rotated, "message") == "tokens refreshed"
}

fn at_int(response: Response, path: List(String)) -> String {
  let assert Ok(value) =
    json.parse(simulate.read_body(response), decode_int_at(path))
  value
}

fn decode_int_at(path: List(String)) -> decode.Decoder(String) {
  decode.at(path, decode.int) |> decode.map(int.to_string)
}
