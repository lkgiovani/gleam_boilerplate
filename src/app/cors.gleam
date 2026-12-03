//// CORS with an allowlist (CORS_ALLOWED_ORIGINS). Only a listed origin gets
//// the headers that let a browser read the answer and send the auth cookies.
//// Any other origin gets none, so the browser blocks the page that asked.

import gleam/http
import gleam/http/request
import gleam/http/response
import gleam/list
import gleam/result
import gleam/string
import wisp.{type Request, type Response}

const methods = "GET, POST, PUT, DELETE, PATCH, OPTIONS"

/// The request headers a browser may send. A wildcard is not accepted
/// together with credentials, and it would allow more than the API reads.
const allowed_headers =
  "authorization, content-type, x-auth-mode, x-device-id, x-request-id"

const exposed_headers =
  "x-request-id, x-ratelimit-limit, x-ratelimit-remaining, x-ratelimit-reset, retry-after"

/// How long (seconds) a browser may cache a preflight answer.
const max_age = "600"

pub fn handle(
  req: Request,
  allowed_origins: List(String),
  next: fn() -> Response,
) -> Response {
  let origin = request.get_header(req, "origin") |> result.unwrap("")
  let allowed = list.contains(allowed_origins, string.lowercase(origin))
  let preflight =
    req.method == http.Options
    && result.is_ok(request.get_header(req, "access-control-request-method"))

  case preflight {
    True ->
      wisp.response(204)
      |> allow(origin, allowed)
      |> preflight_headers(allowed)
      |> response.set_header("content-length", "0")
    False -> next() |> allow(origin, allowed)
  }
}

fn allow(response: Response, origin: String, allowed: Bool) -> Response {
  // The answer depends on the Origin header either way.
  let response = response.prepend_header(response, "vary", "Origin")
  case allowed {
    False -> response
    True ->
      response
      |> response.set_header("access-control-allow-origin", origin)
      |> response.set_header("access-control-allow-credentials", "true")
      |> response.set_header("access-control-expose-headers", exposed_headers)
  }
}

fn preflight_headers(response: Response, allowed: Bool) -> Response {
  case allowed {
    False -> response
    True ->
      response
      |> response.set_header("access-control-allow-methods", methods)
      |> response.set_header("access-control-allow-headers", allowed_headers)
      |> response.set_header("access-control-max-age", max_age)
  }
}
