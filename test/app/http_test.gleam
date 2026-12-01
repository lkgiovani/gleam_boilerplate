import app/container.{Context}
import app/docs
import app/rate_limit
import gleam/dict
import gleam/dynamic/decode
import gleam/http
import gleam/http/response
import gleam/json
import gleam/list
import gleam/string
import shared/infra/http/openapi
import support/test_app.{TestApp, field, send}
import wisp/simulate

fn header(response: response.Response(a), name: String) -> String {
  let assert Ok(value) = response.get_header(response, name)
  value
}

// CORS

pub fn a_preflight_reflects_the_origin_with_credentials_test() {
  let response =
    simulate.request(http.Options, "/api/plans")
    |> simulate.header("origin", "https://app.example.com")
    |> simulate.header("access-control-request-method", "POST")
    |> send(test_app.new(), _)

  assert response.status == 204
  assert header(response, "access-control-allow-origin")
    == "https://app.example.com"
  assert header(response, "access-control-allow-credentials") == "true"
  assert header(response, "access-control-allow-methods")
    == "GET, POST, PUT, DELETE, PATCH, OPTIONS"
  assert header(response, "access-control-allow-headers") == "*"
}

pub fn simple_requests_get_the_cors_headers_test() {
  let with_origin =
    simulate.request(http.Get, "/health")
    |> simulate.header("origin", "https://app.example.com")
    |> send(test_app.new(), _)
  assert with_origin.status == 200
  assert header(with_origin, "access-control-allow-origin")
    == "https://app.example.com"
  assert header(with_origin, "access-control-expose-headers") == "*"

  let without_origin =
    simulate.request(http.Get, "/health") |> send(test_app.new(), _)
  assert response.get_header(without_origin, "access-control-allow-origin")
    == Error(Nil)
}

// Rate limit

pub fn past_the_limit_the_client_gets_429_test() {
  let app = test_app.new()
  let app =
    TestApp(
      ..app,
      ctx: Context(
        ..app.ctx,
        rate_limiter: rate_limit.new(max: 2, window_ms: 60_000),
      ),
    )
  let get = fn(ip) {
    simulate.request(http.Get, "/health")
    |> simulate.header("x-client-ip", ip)
    |> send(app, _)
  }

  let first = get("10.0.0.1")
  assert first.status == 200
  assert header(first, "x-ratelimit-limit") == "2"
  assert header(first, "x-ratelimit-remaining") == "1"
  assert get("10.0.0.1").status == 200

  let limited = get("10.0.0.1")
  assert limited.status == 429
  assert field(limited, "error") == "Too Many Requests"
  assert field(limited, "message") == "Rate limit exceeded, retry in 1 minute"
  assert header(limited, "x-ratelimit-remaining") == "0"
  let assert Ok(_) = response.get_header(limited, "retry-after")

  // Each client address has its own budget.
  assert get("10.0.0.2").status == 200
}

// Request id

pub fn the_request_id_is_echoed_or_generated_test() {
  let app = test_app.new()
  let given =
    simulate.request(http.Get, "/health")
    |> simulate.header("x-request-id", "req-123")
    |> send(app, _)
  assert header(given, "x-request-id") == "req-123"

  let generated = simulate.request(http.Get, "/health") |> send(app, _)
  assert string.length(header(generated, "x-request-id")) == 26
}

// Docs

pub fn the_openapi_document_lists_every_route_test() {
  let response =
    simulate.request(http.Get, "/docs/json") |> send(test_app.new(), _)
  assert response.status == 200
  let body = simulate.read_body(response)
  let assert Ok(version) =
    json.parse(body, decode.at(["openapi"], decode.string))
  assert version == "3.1.0"
  let assert Ok(paths) =
    json.parse(
      body,
      decode.at(["paths"], decode.dict(decode.string, decode.dynamic)),
    )
  assert dict.size(paths) == 27
  let assert Ok(_) =
    json.parse(
      body,
      decode.at(["paths", "/api/plans/{slug}", "get", "summary"], decode.string),
    )

  let ui = simulate.request(http.Get, "/docs") |> send(test_app.new(), _)
  assert ui.status == 200
  assert string.contains(simulate.read_body(ui), "/docs/json")
}

/// Every documented route is served: none answers "Route ... not found".
pub fn every_documented_route_is_routed_test() {
  let app = test_app.new()
  let unrouted =
    docs.routes()
    |> list.filter(fn(route) {
      let path =
        route.path
        |> string.replace("{gateway}", "stripe")
        |> string.replace("{slug}", "pro")
        |> string.replace("{id}", "1")
      let response = simulate.request(route.method, path) |> send(app, _)
      response.status == 404
      && string.starts_with(field(response, "message"), "Route ")
    })
    |> list.map(fn(route) { route.path })
  assert unrouted == []
}

pub fn requests_match_the_most_specific_template_test() {
  let routes = docs.routes()
  let template = fn(method, segments) {
    let assert Ok(route) = openapi.match(routes, method, segments)
    openapi.express_path(route.path)
  }
  assert template(http.Get, ["api", "users", "me"]) == "/api/users/me"
  assert template(http.Get, ["api", "users", "7"]) == "/api/users/:id"
  assert template(http.Head, ["api", "plans", "pro"]) == "/api/plans/:slug"
  assert openapi.match(routes, http.Get, ["nope"]) == Error(Nil)
}
