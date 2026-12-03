//// Web origins (`scheme://host[:port]`), for the allowlists of CORS and of
//// the URLs a payment gateway may send the user back to.

import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import gleam/uri

/// The normalized origin of an absolute http(s) URL: lowercase, without the
/// default port. Anything else (relative URLs, other schemes, credentials in
/// the authority) has no origin.
pub fn of(url: String) -> Result(String, Nil) {
  case uri.parse(url) {
    Ok(uri.Uri(
      scheme: Some(scheme),
      userinfo: None,
      host: Some(host),
      port:,
      ..,
    ))
      if host != ""
    -> {
      let scheme = string.lowercase(scheme)
      case scheme, port {
        "http", None | "http", Some(80) | "https", None | "https", Some(443) ->
          Ok(scheme <> "://" <> string.lowercase(host))
        "http", Some(port) | "https", Some(port) ->
          Ok(
            scheme
            <> "://"
            <> string.lowercase(host)
            <> ":"
            <> int.to_string(port),
          )
        _, _ -> Error(Nil)
      }
    }
    _ -> Error(Nil)
  }
}

/// Parses a comma-separated list of origins. Fails with the first entry that
/// is not an origin (a URL with a path is not one).
pub fn parse_list(raw: String) -> Result(List(String), String) {
  string.split(raw, ",")
  |> list.map(string.trim)
  |> list.filter(fn(entry) { entry != "" })
  |> list.try_map(fn(entry) {
    case of(entry), uri.parse(entry) {
      Ok(origin), Ok(uri.Uri(path: "", query: None, fragment: None, ..))
      | Ok(origin), Ok(uri.Uri(path: "/", query: None, fragment: None, ..))
      -> Ok(origin)
      _, _ -> Error(entry)
    }
  })
}

/// Whether `url` is an absolute http(s) URL of one of the `allowed` origins.
pub fn allows(allowed: List(String), url: String) -> Bool {
  case of(url) {
    Ok(origin) -> list.contains(allowed, origin)
    Error(Nil) -> False
  }
}
