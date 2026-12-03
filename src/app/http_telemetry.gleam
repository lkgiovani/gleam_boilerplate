//// What every request goes through first: its id (`x-request-id`, generated
//// when absent or malformed and echoed back), a server span and the HTTP
//// metrics. The route of spans and metrics is the documented template
//// (`/api/plans/:slug`), never the raw path, and the method is one of the
//// known ones, so the number of series does not depend on what clients send.

import app/telemetry
import gleam/http
import gleam/http/request
import gleam/http/response
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import gleam/time/duration
import gleam/time/timestamp
import shared/infra/http/openapi.{type Route}
import shared/infra/observability/tracing.{IntAttribute, StringAttribute}
import wisp.{type Request, type Response}

/// Requests that match no route share one label.
const unmatched_route = "UNMATCHED"

/// Methods outside the known ones share one label (the OpenTelemetry
/// convention), so a client cannot create a metric series per made-up method.
const other_method = "_OTHER"

const max_request_id_length = 64

pub fn observe(
  req: Request,
  routes: List(Route),
  handle: fn() -> Response,
) -> Response {
  let request_id = case request.get_header(req, "x-request-id") {
    Ok(id) ->
      case is_request_id(id) {
        True -> id
        False -> wisp.random_string(26)
      }
    Error(Nil) -> wisp.random_string(26)
  }
  telemetry.set_request_id(request_id)

  let method = method_label(req.method)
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

/// A client may name its request, within limits: the id goes into every log
/// line and into a response header, so it is short and made only of
/// characters that cannot break either.
pub fn is_request_id(id: String) -> Bool {
  let length = string.byte_size(id)
  length > 0
  && length <= max_request_id_length
  && list.all(string.to_utf_codepoints(id), fn(codepoint) {
    let char = string.utf_codepoint_to_int(codepoint)
    { char >= 48 && char <= 57 }
    || { char >= 65 && char <= 90 }
    || { char >= 97 && char <= 122 }
    || char == 45
    || char == 46
    || char == 95
  })
}

pub fn method_label(method: http.Method) -> String {
  case method {
    http.Other(_) -> other_method
    known -> known |> http.method_to_string |> string.uppercase
  }
}
