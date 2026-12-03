import app/container.{Context}
import app/docs
import app/http_telemetry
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

pub fn a_preflight_allows_only_listed_origins_test() {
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
  assert header(response, "access-control-allow-headers")
    == "authorization, content-type, x-auth-mode, x-device-id, x-request-id"

  let foreign =
    simulate.request(http.Options, "/api/plans")
    |> simulate.header("origin", "https://evil.example")
    |> simulate.header("access-control-request-method", "POST")
    |> send(test_app.new(), _)
  assert response.get_header(foreign, "access-control-allow-origin")
    == Error(Nil)
  assert response.get_header(foreign, "access-control-allow-credentials")
    == Error(Nil)
}

pub fn simple_requests_get_the_cors_headers_test() {
  let with_origin =
    simulate.request(http.Get, "/health")
    |> simulate.header("origin", "https://app.example.com")
    |> send(test_app.new(), _)
  assert with_origin.status == 200
  assert header(with_origin, "access-control-allow-origin")
    == "https://app.example.com"
  assert string.contains(
    header(with_origin, "access-control-expose-headers"),
    "x-request-id",
  )

  let foreign =
    simulate.request(http.Get, "/health")
    |> simulate.header("origin", "https://evil.example")
    |> send(test_app.new(), _)
  assert response.get_header(foreign, "access-control-allow-origin")
    == Error(Nil)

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

  // An id that could forge log lines or headers is replaced.
  let forged =
    simulate.request(http.Get, "/health")
    |> simulate.header("x-request-id", "abc\" level=error msg=\"forged")
    |> send(app, _)
  assert string.length(header(forged, "x-request-id")) == 26
  assert !http_telemetry.is_request_id(string.repeat("a", 65))
  assert http_telemetry.is_request_id("req_1.A-b")
}

pub fn made_up_methods_share_one_metric_label_test() {
  assert http_telemetry.method_label(http.Get) == "GET"
  assert http_telemetry.method_label(http.Other("XYZ123")) == "_OTHER"
}

// Security headers

pub fn every_answer_carries_the_security_headers_test() {
  let response =
    simulate.request(http.Get, "/health") |> send(test_app.new(), _)
  assert header(response, "x-content-type-options") == "nosniff"
  assert header(response, "x-frame-options") == "DENY"
  assert header(response, "referrer-policy") == "no-referrer"
  assert string.contains(
    header(response, "content-security-policy"),
    "default-src 'none'",
  )
  assert response.get_header(response, "strict-transport-security")
    == Error(Nil)

  let production =
    test_app.new_with(test_app.Options(..test_app.options(), production: True))
  let secured = simulate.request(http.Get, "/health") |> send(production, _)
  assert string.starts_with(
    header(secured, "strict-transport-security"),
    "max-age=",
  )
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
  assert dict.size(paths) == 28
  let assert Ok(_) =
    json.parse(
      body,
      decode.at(["paths", "/api/plans/{slug}", "get", "summary"], decode.string),
    )

  let ui = simulate.request(http.Get, "/docs") |> send(test_app.new(), _)
  assert ui.status == 200
  let html = simulate.read_body(ui)
  assert string.contains(html, "/docs/json")
  // Pinned to one version, with integrity hashes.
  assert string.contains(html, "swagger-ui-dist@5.36.0/")
  assert string.contains(html, "integrity=\"sha384-")
  assert string.contains(header(ui, "content-security-policy"), "'sha256-")
}

pub fn the_docs_can_be_turned_off_test() {
  let app =
    test_app.new_with(
      test_app.Options(..test_app.options(), docs_enabled: False),
    )
  assert { simulate.request(http.Get, "/docs") |> send(app, _) }.status == 404
  assert { simulate.request(http.Get, "/docs/json") |> send(app, _) }.status
    == 404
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
