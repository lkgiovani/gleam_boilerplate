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
import modules/users/domain/user.{UserSnapshot}
import shared/infra/http/rate_limiter.{Limit}
import support/auth_fakes
import support/in_memory_security_repository
import support/table
import support/test_app.{type TestApp, Options, at, bearer, field, send}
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

fn confirm(app: TestApp, email: String) -> Response {
  let token = auth_fakes.last_token(app.outbox, "confirmation", email)
  post("/auth/confirm-email", [#("token", token)]) |> send(app, _)
}

/// Registers, confirms the email and signs in: the session of a new user.
fn sign_up(app: TestApp, email: String) -> Response {
  let assert 201 = register(app, email).status
  let assert 200 = confirm(app, email).status
  let session = login(app, email, password)
  let assert 200 = session.status
  session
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

fn has_body_field(response: Response, name: String) -> Bool {
  string.contains(simulate.read_body(response), "\"" <> name <> "\"")
}

// Registration

pub fn register_sends_the_confirmation_and_opens_no_session_test() {
  let app = test_app.new()
  let response = register(app, "ana@example.com")

  assert response.status == 201
  assert !has_body_field(response, "token_pair")
  assert set_cookies(response) == []
  assert string.length(auth_fakes.last_token(
      app.outbox,
      "confirmation",
      "ana@example.com",
    ))
    == 64

  let before = login(app, "ana@example.com", password)
  assert before.status == 403
  assert field(before, "message") == "email not verified"
}

pub fn register_answers_a_taken_email_like_a_free_one_test() {
  let app = test_app.new()
  let first = register(app, "ana@example.com")
  let second = register(app, "ana@example.com")

  assert second.status == first.status
  assert simulate.read_body(second) == simulate.read_body(first)
}

pub fn without_verification_register_opens_a_session_test() {
  let app =
    test_app.new_with(
      Options(..test_app.options(), require_email_verification: False),
    )
  let response = register(app, "ana@example.com")

  assert response.status == 201
  assert at(response, ["user", "email"]) == "ana@example.com"
  assert me(app, access_token(response)).status == 200

  let taken = register(app, "ana@example.com")
  assert taken.status == 409
  // The address stays out of messages: they reach logs and traces.
  assert field(taken, "message") == "email already in use"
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

  let invalid = fn(email) {
    post("/auth/register", [
      #("name", "Ana"),
      #("email", email),
      #("password", password),
    ])
    |> send(app, _)
  }
  assert invalid("ana@example.com\r\nBcc: x@evil.com").status == 400
  assert invalid("ana@example.com, x@evil.com").status == 400
  assert invalid("<ana@example.com>").status == 400
  assert invalid("ana@@example.com").status == 400
  assert table.values(app.outbox) == []
}

pub fn emails_are_stored_and_matched_in_lowercase_test() {
  let app = test_app.new()
  let _ = register(app, "  Ana@Example.COM ")
  let _ = confirm(app, "ana@example.com")

  assert login(app, "ANA@example.com", password).status == 200
}

pub fn json_routes_require_a_json_content_type_test() {
  let app = test_app.new()
  let response =
    simulate.request(http.Post, "/auth/login")
    |> simulate.string_body("{\"email\":\"a@b.com\",\"password\":\"x\"}")
    |> simulate.header("content-type", "text/plain")
    |> send(app, _)

  assert response.status == 415
}

// Sign in

pub fn login_returns_a_token_pair_test() {
  let app = test_app.new()
  let response = sign_up(app, "ana@example.com")

  assert at(response, ["user", "name"]) == "Ana"
  assert me(app, access_token(response)).status == 200
}

pub fn unknown_emails_and_wrong_passwords_get_the_same_answer_test() {
  let app = test_app.new()
  let _ = sign_up(app, "ana@example.com")

  let wrong = login(app, "ana@example.com", "wrong-password")
  let unknown = login(app, "nobody@example.com", "wrong-password")
  assert wrong.status == 401
  assert simulate.read_body(unknown) == simulate.read_body(wrong)
  assert field(wrong, "message") == "invalid credentials"

  let missing = login(app, "ana@example.com", "")
  assert missing.status == 400
}

pub fn blocked_accounts_cannot_log_in_test() {
  let app = test_app.new()
  let session = sign_up(app, "ana@example.com")
  let assert Ok(user_id) = int.parse(at_int(session, ["user", "id"]))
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
  assert me(app, access_token(session)).status == 403
}

pub fn login_is_rate_limited_per_address_and_per_account_test() {
  let app =
    test_app.new_with(
      Options(
        ..test_app.options(),
        auth_ip_limit: Limit(max: 3, window_ms: 60_000),
      ),
    )
  let attempt = fn(ip) {
    post("/auth/login", [#("email", "ana@example.com"), #("password", "x")])
    |> simulate.header("x-client-ip", ip)
    |> send(app, _)
  }
  assert attempt("10.0.0.1").status == 401
  assert attempt("10.0.0.1").status == 401
  assert attempt("10.0.0.1").status == 401
  let limited = attempt("10.0.0.1")
  assert limited.status == 429
  assert list.key_find(limited.headers, "retry-after") |> result_is_ok
  assert attempt("10.0.0.2").status == 401

  let per_account =
    test_app.new_with(
      Options(
        ..test_app.options(),
        auth_account_limit: Limit(max: 2, window_ms: 60_000),
      ),
    )
  let guess = fn(ip) {
    post("/auth/login", [#("email", "Ana@Example.com"), #("password", "x")])
    |> simulate.header("x-client-ip", ip)
    |> send(per_account, _)
  }
  assert guess("10.0.0.1").status == 401
  assert guess("10.0.0.2").status == 401
  assert guess("10.0.0.3").status == 429
}

// Tokens and sessions

pub fn refresh_rotates_the_pair_test() {
  let app = test_app.new()
  let session = sign_up(app, "ana@example.com")
  let response = refresh(app, refresh_token(session))

  assert response.status == 200
  assert refresh_token(response) != refresh_token(session)
  assert me(app, access_token(response)).status == 200
}

pub fn replaying_a_refresh_token_revokes_the_family_test() {
  let app = test_app.new()
  let session = sign_up(app, "ana@example.com")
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

pub fn logout_ends_every_session_of_the_user_test() {
  let app = test_app.new()
  let laptop = sign_up(app, "ana@example.com")
  let phone = login(app, "ana@example.com", password)

  let response =
    simulate.request(http.Post, "/auth/logout")
    |> bearer(access_token(laptop))
    |> send(app, _)
  assert response.status == 200
  assert field(response, "message") == "logged out successfully"

  let after = me(app, access_token(laptop))
  assert after.status == 401
  assert field(after, "message") == "token has been revoked"
  assert me(app, access_token(phone)).status == 401
  assert refresh(app, refresh_token(laptop)).status == 401
  assert refresh(app, refresh_token(phone)).status == 401
}

pub fn logout_requires_authentication_test() {
  let app = test_app.new()
  assert send(app, simulate.request(http.Post, "/auth/logout")).status == 401
}

pub fn the_account_decides_admin_and_active_not_the_token_test() {
  let app = test_app.new()
  let root = test_app.seed_user(app, "Root", "root@example.com", True)
  let token = test_app.token_for(root)
  let by_id = fn() {
    simulate.request(http.Get, "/api/users/" <> int.to_string(user.id(root)))
    |> bearer(token)
    |> send(app, _)
  }
  assert by_id().status == 200

  // Demoted: the token still says admin, the account no longer does.
  let assert Ok(demoted) =
    app.users.save(
      root,
      user.restore(UserSnapshot(..user.snapshot(root), admin: False)),
    )
  assert by_id().status == 403

  // Disabled: no request goes through, and the session cannot be renewed.
  let assert Ok(_) =
    app.users.save(
      demoted,
      user.restore(UserSnapshot(..user.snapshot(demoted), active: False)),
    )
  let disabled = me(app, token)
  assert disabled.status == 401
  assert field(disabled, "message") == "account disabled"
}

pub fn a_disabled_account_cannot_refresh_test() {
  let app = test_app.new()
  let session = sign_up(app, "ana@example.com")
  let assert Ok(ana) = app.users.get_by_email("ana@example.com")
  let assert Ok(_) =
    app.users.save(
      ana,
      user.restore(UserSnapshot(..user.snapshot(ana), active: False)),
    )

  let response = refresh(app, refresh_token(session))
  assert response.status == 401
  assert field(response, "message") == "account disabled"
}

// Email confirmation

pub fn the_emailed_link_opens_a_page_that_changes_nothing_test() {
  let app = test_app.new()
  let _ = register(app, "ana@example.com")
  let token =
    auth_fakes.last_token(app.outbox, "confirmation", "ana@example.com")

  let page =
    send(app, simulate.request(http.Get, "/auth/confirm-email?token=" <> token))
  assert page.status == 200
  assert string.contains(simulate.read_body(page), "<form")
    || string.contains(simulate.read_body(page), "<button")
  let assert Ok(csp) = list.key_find(page.headers, "content-security-policy")
  assert string.contains(csp, "script-src 'sha256-")
  // Opening the link (a mail scanner does) confirms nothing.
  assert login(app, "ana@example.com", password).status == 403

  let response =
    post("/auth/confirm-email", [#("token", token)]) |> send(app, _)
  assert response.status == 200
  assert field(response, "message") == "email confirmed"

  let session = login(app, "ana@example.com", password)
  assert string.contains(simulate.read_body(session), "\"email_verified\":true")

  let again = post("/auth/confirm-email", [#("token", token)]) |> send(app, _)
  assert again.status == 409
  assert field(again, "message") == "Token already used"
}

pub fn the_reset_link_opens_an_existing_page_test() {
  let app = test_app.new()
  let page = send(app, simulate.request(http.Get, "/auth/reset-password"))
  assert page.status == 200
  assert string.contains(simulate.read_body(page), "type=\"password\"")
}

pub fn confirm_email_with_an_unknown_token_is_not_found_test() {
  let app = test_app.new()
  let response =
    post("/auth/confirm-email", [#("token", "nope")]) |> send(app, _)

  assert response.status == 404
  assert field(response, "message") == "Invalid or expired token"
}

pub fn resend_verification_replaces_the_link_and_reveals_nothing_test() {
  let app = test_app.new()
  let _ = register(app, "ana@example.com")
  let first =
    auth_fakes.last_token(app.outbox, "confirmation", "ana@example.com")

  let known =
    post("/auth/resend-verification", [#("email", "ana@example.com")])
    |> send(app, _)
  let unknown =
    post("/auth/resend-verification", [#("email", "nobody@example.com")])
    |> send(app, _)
  assert known.status == 200
  assert simulate.read_body(unknown) == simulate.read_body(known)

  let second =
    auth_fakes.last_token(app.outbox, "confirmation", "ana@example.com")
  assert second != first
  assert post("/auth/confirm-email", [#("token", first)])
    |> send(app, _)
    |> fn(r: Response) { r.status }
    != 200
  assert post("/auth/confirm-email", [#("token", second)])
    |> send(app, _)
    |> fn(r: Response) { r.status }
    == 200
}

// Password reset and change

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

fn forgot(app: TestApp, email: String) -> String {
  let assert 200 =
    post("/auth/forgot-password", [#("email", email)])
    |> send(app, _)
    |> fn(r: Response) { r.status }
  auth_fakes.last_token(app.outbox, "reset_password", email)
}

pub fn reset_password_locks_out_every_existing_session_test() {
  let app = test_app.new()
  let session = sign_up(app, "ana@example.com")
  let older = forgot(app, "ana@example.com")
  let token = forgot(app, "ana@example.com")

  // Only the newest link works.
  let stale =
    post("/auth/reset-password", [
      #("token", older),
      #("new_password", "brand-new-password"),
    ])
    |> send(app, _)
  assert stale.status != 200

  let reset =
    post("/auth/reset-password", [
      #("token", token),
      #("new_password", "brand-new-password"),
    ])
    |> send(app, _)
  assert reset.status == 200

  assert login(app, "ana@example.com", "brand-new-password").status == 200
  assert login(app, "ana@example.com", password).status == 401
  assert me(app, access_token(session)).status == 401
  assert refresh(app, refresh_token(session)).status == 401
}

pub fn a_rejected_new_password_keeps_the_reset_token_usable_test() {
  let app = test_app.new()
  let _ = sign_up(app, "ana@example.com")
  let token = forgot(app, "ana@example.com")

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

pub fn change_password_checks_the_current_one_and_ends_the_sessions_test() {
  let app = test_app.new()
  let session = sign_up(app, "ana@example.com")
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
  assert me(app, access_token(session)).status == 401
  assert refresh(app, refresh_token(session)).status == 401
}

// Cookie mode

pub fn cookie_mode_delivers_tokens_in_http_only_cookies_test() {
  let app = test_app.new()
  let _ = sign_up(app, "ana@example.com")
  let response =
    post("/auth/login", [#("email", "ana@example.com"), #("password", password)])
    |> simulate.header("x-auth-mode", "cookie")
    |> send(app, _)

  assert response.status == 200
  assert !has_body_field(response, "token_pair")

  let assert [access, refresh] =
    set_cookies(response) |> list.sort(string.compare)
  assert string.starts_with(access, "access_token=")
  assert string.contains(access, "HttpOnly")
  assert string.starts_with(refresh, "refresh_token=")
  assert string.contains(refresh, "Path=/auth/refresh")

  let assert Ok(#(_, raw)) = string.split_once(refresh, "=")
  let assert Ok(#(value, _)) = string.split_once(raw, ";")

  // Without the mode header, a token from the cookie is still answered in
  // cookies: a script cannot trade the cookie for readable tokens.
  let rotated =
    simulate.request(http.Post, "/auth/refresh")
    |> simulate.header("cookie", "refresh_token=" <> value)
    |> send(app, _)
  assert rotated.status == 200
  assert field(rotated, "message") == "tokens refreshed"
  assert !has_body_field(rotated, "token_pair")
  assert list.length(set_cookies(rotated)) == 2
}

fn result_is_ok(result: Result(a, b)) -> Bool {
  case result {
    Ok(_) -> True
    Error(_) -> False
  }
}

fn at_int(response: Response, path: List(String)) -> String {
  let assert Ok(value) =
    json.parse(simulate.read_body(response), decode_int_at(path))
  value
}

fn decode_int_at(path: List(String)) -> decode.Decoder(String) {
  decode.at(path, decode.int) |> decode.map(int.to_string)
}
