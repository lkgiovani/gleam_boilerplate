//// What every request goes through first: its id (`x-request-id`, generated
//// when absent and echoed back), a server span and the HTTP metrics. The
//// route of spans and metrics is the documented template
//// (`/api/plans/:slug`), never the raw path, so one route is one series.

import app/telemetry
import gleam/http
import gleam/http/request
import gleam/http/response
import gleam/int
import gleam/result
import gleam/string
import gleam/time/duration
import gleam/time/timestamp
import shared/infra/http/openapi.{type Route}
import shared/infra/observability/tracing.{IntAttribute, StringAttribute}
import wisp.{type Request, type Response}

/// Requests that match no route share one label.
const unmatched_route = "UNMATCHED"

pub fn observe(
  req: Request,
  routes: List(Route),
  handle: fn() -> Response,
) -> Response {
  let request_id = case request.get_header(req, "x-request-id") {
    Ok(id) if id != "" -> id
    _ -> wisp.random_string(26)
  }
  telemetry.set_request_id(request_id)

  let method = req.method |> http.method_to_string |> string.uppercase
  let route =
    openapi.match(routes, req.method, wisp.path_segments(req))
    |> result.map(fn(route) { openapi.express_path(route.path) })
    |> result.unwrap(unmatched_route)

  tracing.continue_trace(req.headers)
  let span_name = case route {
    "UNMATCHED" -> method
    _ -> method <> " " <> route
  }
  use <- tracing.with_span(span_name, tracing.Server, [
    StringAttribute("http.request.method", method),
    StringAttribute("http.route", route),
    StringAttribute("url.path", req.path),
  ])

  let start = timestamp.system_time()
  telemetry.request_started(method, route)
  case request.get_header(req, "content-length") |> result.try(int.parse) {
    Ok(bytes) if bytes > 0 -> telemetry.request_body_size(method, route, bytes)
    _ -> Nil
  }

  let response = handle()

  let seconds =
    timestamp.difference(start, timestamp.system_time())
    |> duration.to_seconds
  telemetry.request_finished(method, route, response.status, seconds)
  tracing.set_attributes([
    IntAttribute("http.response.status_code", response.status),
  ])
  case response.status >= 500 {
    True -> tracing.set_error(int.to_string(response.status), "server error")
    False -> Nil
  }

  response.set_header(response, "x-request-id", request_id)
}
