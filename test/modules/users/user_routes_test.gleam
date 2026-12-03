import gleam/http
import gleam/json
import gleam/string
import support/test_app.{as_user, field, seed_user, send}
import wisp/simulate

pub fn me_without_token_is_unauthorized_test() {
  let app = test_app.new()
  let response = send(app, simulate.request(http.Get, "/api/users/me"))

  assert response.status == 401
  assert field(response, "error") == "Unauthorized"
  assert field(response, "message") == "missing authentication token"
}

pub fn me_with_invalid_token_is_unauthorized_test() {
  let app = test_app.new()
  let response =
    simulate.request(http.Get, "/api/users/me")
    |> simulate.header("authorization", "Bearer not.a.jwt")
    |> send(app, _)

  assert response.status == 401
  assert field(response, "message") == "invalid or expired token"
}

pub fn token_is_also_read_from_the_access_token_cookie_test() {
  let app = test_app.new()
  let ana = seed_user(app, "Ana", "ana@example.com", False)
  let response =
    simulate.request(http.Get, "/api/users/me")
    |> simulate.header("cookie", "access_token=" <> test_app.token_for(ana))
    |> send(app, _)

  assert response.status == 200
}

pub fn get_me_returns_the_profile_test() {
  let app = test_app.new()
  let ana = seed_user(app, "Ana", "ana@example.com", False)
  let response =
    simulate.request(http.Get, "/api/users/me") |> as_user(ana) |> send(app, _)

  assert response.status == 200
  let body = simulate.read_body(response)
  assert string.contains(body, "\"email\":\"ana@example.com\"")
  assert string.contains(body, "\"img_url\":null")
  assert string.contains(body, "\"email_verified\":false")
  assert !string.contains(body, "password")
}

pub fn update_me_changes_the_profile_test() {
  let app = test_app.new()
  let ana = seed_user(app, "Ana", "ana@example.com", False)
  let response =
    simulate.request(http.Put, "/api/users/me")
    |> simulate.json_body(
      json.object([
        #("name", json.string("Ana Maria")),
        #("img_url", json.string("https://img/ana.png")),
      ]),
    )
    |> as_user(ana)
    |> send(app, _)

  assert response.status == 200
  assert field(response, "name") == "Ana Maria"
  assert field(response, "img_url") == "https://img/ana.png"
}

pub fn update_me_without_fields_is_a_bad_request_test() {
  let app = test_app.new()
  let ana = seed_user(app, "Ana", "ana@example.com", False)
  let response =
    simulate.request(http.Put, "/api/users/me")
    |> simulate.json_body(json.object([]))
    |> as_user(ana)
    |> send(app, _)

  assert response.status == 400
  assert field(response, "message") == "No fields to update"
}

pub fn update_me_with_wrong_types_is_unprocessable_test() {
  let app = test_app.new()
  let ana = seed_user(app, "Ana", "ana@example.com", False)
  let response =
    simulate.request(http.Put, "/api/users/me")
    |> simulate.json_body(json.object([#("name", json.int(1))]))
    |> as_user(ana)
    |> send(app, _)

  assert response.status == 422
  assert field(response, "message") == "Validation failed"
  assert string.contains(simulate.read_body(response), "\"details\":{\"/name\"")
}

pub fn create_user_requires_an_admin_test() {
  let app = test_app.new()
  let ana = seed_user(app, "Ana", "ana@example.com", False)
  let response =
    simulate.request(http.Post, "/api/users")
    |> simulate.json_body(new_user_body("Bia", "bia@example.com"))
    |> as_user(ana)
    |> send(app, _)

  assert response.status == 403
  assert field(response, "message") == "admin access required"
}

pub fn admin_creates_a_user_test() {
  let app = test_app.new()
  let admin = seed_user(app, "Admin", "admin@example.com", True)
  let response =
    simulate.request(http.Post, "/api/users")
    |> simulate.json_body(new_user_body("Bia", "bia@example.com"))
    |> as_user(admin)
    |> send(app, _)

  assert response.status == 201
  assert simulate.read_body(response)
    == "{\"id\":2,\"name\":\"Bia\",\"email\":\"bia@example.com\"}"
}

pub fn creating_a_taken_email_is_a_conflict_test() {
  let app = test_app.new()
  let admin = seed_user(app, "Admin", "admin@example.com", True)
  let response =
    simulate.request(http.Post, "/api/users")
    |> simulate.json_body(new_user_body("Other", "admin@example.com"))
    |> as_user(admin)
    |> send(app, _)

  assert response.status == 409
  assert field(response, "message") == "email already in use"
}

pub fn creating_without_a_name_is_a_bad_request_test() {
  let app = test_app.new()
  let admin = seed_user(app, "Admin", "admin@example.com", True)
  let response =
    simulate.request(http.Post, "/api/users")
    |> simulate.json_body(
      json.object([#("email", json.string("x@example.com"))]),
    )
    |> as_user(admin)
    |> send(app, _)

  assert response.status == 400
  assert field(response, "message") == "Name and email are required"
}

pub fn invalid_json_is_a_bad_request_test() {
  let app = test_app.new()
  let admin = seed_user(app, "Admin", "admin@example.com", True)
  let response =
    simulate.request(http.Post, "/api/users")
    |> simulate.string_body("{not json")
    |> simulate.header("content-type", "application/json")
    |> as_user(admin)
    |> send(app, _)

  assert response.status == 400
}

pub fn a_body_that_is_not_declared_json_is_refused_test() {
  let app = test_app.new()
  let admin = seed_user(app, "Admin", "admin@example.com", True)
  let response =
    simulate.request(http.Post, "/api/users")
    |> simulate.string_body("{\"name\":\"Ana\",\"email\":\"ana@example.com\"}")
    |> as_user(admin)
    |> send(app, _)

  assert response.status == 415
}

pub fn admin_gets_a_user_by_id_test() {
  let app = test_app.new()
  let admin = seed_user(app, "Admin", "admin@example.com", True)
  let _ = seed_user(app, "Ana", "ana@example.com", False)
  let response =
    simulate.request(http.Get, "/api/users/2") |> as_user(admin) |> send(app, _)

  assert response.status == 200
  assert field(response, "email") == "ana@example.com"
}

pub fn unknown_user_is_not_found_test() {
  let app = test_app.new()
  let admin = seed_user(app, "Admin", "admin@example.com", True)
  let response =
    simulate.request(http.Get, "/api/users/999")
    |> as_user(admin)
    |> send(app, _)

  assert response.status == 404
  assert field(response, "message") == "User not found"
}

pub fn non_numeric_id_is_unprocessable_test() {
  let app = test_app.new()
  let admin = seed_user(app, "Admin", "admin@example.com", True)
  let response =
    simulate.request(http.Get, "/api/users/abc")
    |> as_user(admin)
    |> send(app, _)

  assert response.status == 422
}

pub fn unknown_route_is_not_found_test() {
  let app = test_app.new()
  let response = send(app, simulate.request(http.Delete, "/api/users/1"))

  assert response.status == 404
  assert field(response, "message") == "Route DELETE:/api/users/1 not found"
}

fn new_user_body(name: String, email: String) -> json.Json {
  json.object([#("name", json.string(name)), #("email", json.string(email))])
}
