//// CORS as the TypeScript service configures it: any origin is reflected,
//// with credentials (the auth cookies), every header allowed and exposed.

import gleam/http
import gleam/http/request
import gleam/http/response
import gleam/result
import wisp.{type Request, type Response}

const methods = "GET, POST, PUT, DELETE, PATCH, OPTIONS"

pub fn handle(req: Request, next: fn() -> Response) -> Response {
  let origin = request.get_header(req, "origin") |> result.unwrap("")
  let preflight =
    req.method == http.Options
    && result.is_ok(request.get_header(req, "access-control-request-method"))

  case preflight {
    True ->
      wisp.response(204)
      |> allow(origin)
      |> response.set_header("access-control-allow-methods", methods)
      |> response.set_header("access-control-allow-headers", "*")
      |> response.set_header("content-length", "0")
    False -> next() |> allow(origin)
  }
}

fn allow(response: Response, origin: String) -> Response {
  case origin {
    "" -> response
    _ ->
      response
      |> response.set_header("access-control-allow-origin", origin)
      |> response.set_header("access-control-allow-credentials", "true")
      |> response.set_header("access-control-expose-headers", "*")
      |> response.prepend_header("vary", "Origin")
  }
}
