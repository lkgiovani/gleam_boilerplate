//// The response headers every answer carries. The API serves JSON to
//// programs, so the defaults are the strictest: nothing may be framed,
//// sniffed, cached or loaded. A handler that needs more (the HTML pages)
//// sets its own header and keeps it.

import gleam/http/response
import gleam/list
import wisp.{type Response}

const defaults = [
  #("x-content-type-options", "nosniff"),
  #("x-frame-options", "DENY"),
  #("referrer-policy", "no-referrer"),
  #("content-security-policy", "default-src 'none'; frame-ancestors 'none'"),
  #("cross-origin-resource-policy", "same-site"),
  #("cache-control", "no-store"),
]

/// One year. Sent only in production, where the service is behind TLS.
const hsts = "max-age=31536000; includeSubDomains"

pub fn apply(production: Bool, next: fn() -> Response) -> Response {
  let response =
    list.fold(defaults, next(), fn(response, header) {
      case response.get_header(response, header.0) {
        Ok(_) -> response
        Error(Nil) -> response.set_header(response, header.0, header.1)
      }
    })
  case production {
    True -> response.set_header(response, "strict-transport-security", hsts)
    False -> response
  }
}
