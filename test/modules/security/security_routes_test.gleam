import gleam/http
import gleam/int
import gleam/json
import gleam/list
import modules/users/domain/user
import support/auth_fakes
import support/test_app.{type TestApp, as_user, at, field, seed_user, send}
import wisp.{type Response}
import wisp/simulate

const password = "s3cret-password"

fn post(path: String, body: List(#(String, String))) -> wisp.Request {
  simulate.request(http.Post, path)
  |> simulate.json_body(
    json.object(list.map(body, fn(pair) { #(pair.0, json.string(pair.1)) })),
  )
}

fn login(app: TestApp) -> Response {
  post("/auth/login", [#("email", "ana@example.com"), #("password", password)])
  |> send(app, _)
}

fn replay_a_refresh_token(app: TestApp) -> Nil {
  let refresh_token = at(login(app), ["token_pair", "refresh_token"])
  let refresh = fn() {
    post("/auth/refresh", [#("refresh_token", refresh_token)]) |> send(app, _)
  }
  assert refresh().status == 200
  assert field(refresh(), "message") == "token reuse detected"
}

fn unblock(app: TestApp, admin, user_id: Int) -> Response {
  simulate.request(
    http.Post,
    "/api/security/users/" <> int.to_string(user_id) <> "/unblock",
  )
  |> as_user(admin)
  |> send(app, _)
}

pub fn three_replays_block_the_account_until_an_admin_unblocks_it_test() {
  let app = test_app.new()
  let assert 201 =
    post("/auth/register", [
      #("name", "Ana"),
      #("email", "ana@example.com"),
      #("password", password),
    ])
    |> send(app, _)
    |> fn(r: Response) { r.status }
  let token =
    auth_fakes.last_token(app.outbox, "confirmation", "ana@example.com")
  let assert 200 =
    post("/auth/confirm-email", [#("token", token)])
    |> send(app, _)
    |> fn(r: Response) { r.status }
  let assert Ok(ana) = app.users.get_by_email("ana@example.com")
  let ana_id = user.id(ana)
  let admin = seed_user(app, "Admin", "admin@example.com", True)
  let bia = seed_user(app, "Bia", "bia@example.com", False)

  replay_a_refresh_token(app)
  replay_a_refresh_token(app)
  assert login(app).status == 200

  replay_a_refresh_token(app)
  let blocked = login(app)
  assert blocked.status == 403
  assert field(blocked, "message")
    == "account blocked: Auto-block: 3 CRITICAL activities in 1h0m0s"

  assert unblock(app, bia, ana_id).status == 403

  let lifted = unblock(app, admin, ana_id)
  assert lifted.status == 200
  assert field(lifted, "message") == "user unblocked"
  assert login(app).status == 200

  let nothing_left = unblock(app, admin, ana_id)
  assert nothing_left.status == 404
  assert field(nothing_left, "message") == "No active block found for user"
}
