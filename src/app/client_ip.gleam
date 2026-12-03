//// Which address a request comes from. The socket peer is the only address a
//// client cannot choose. `X-Forwarded-For` is read only when the peer is one
//// of the configured proxies (TRUSTED_PROXIES): otherwise any client would
//// pick the address the rate limits and the audit trail see.

import gleam/list
import gleam/result
import gleam/string
import shared/infra/http/request as http_request

/// An address or a CIDR block.
pub type Network

pub opaque type TrustedProxies {
  TrustedProxies(networks: List(Network))
}

/// The trace context headers. From an untrusted peer they are dropped, so a
/// client cannot attach its requests to a trace of its choosing.
const trace_headers = ["traceparent", "tracestate", "baggage"]

@external(erlang, "client_ip_ffi", "parse_network")
fn parse_network(raw: String) -> Result(Network, Nil)

@external(erlang, "client_ip_ffi", "contains")
fn contains(network: Network, ip: String) -> Bool

@external(erlang, "client_ip_ffi", "is_address")
fn is_address(raw: String) -> Bool

pub fn none() -> TrustedProxies {
  TrustedProxies([])
}

/// A comma separated list of addresses and CIDR blocks
/// (`10.0.0.0/8, 172.18.0.2, ::1`). Empty trusts no proxy.
pub fn parse(raw: String) -> Result(TrustedProxies, String) {
  raw
  |> string.split(",")
  |> list.map(string.trim)
  |> list.filter(fn(entry) { entry != "" })
  |> list.try_map(fn(entry) {
    case parse_network(entry) {
      Ok(network) -> Ok(network)
      Error(Nil) ->
        Error("expected an IP address or a CIDR block, got " <> entry)
    }
  })
  |> result.map(TrustedProxies)
}

pub fn is_trusted(proxies: TrustedProxies, ip: String) -> Bool {
  list.any(proxies.networks, contains(_, ip))
}

/// The client address: the peer, or, behind trusted proxies, the nearest hop
/// of `X-Forwarded-For` that is not one of them.
pub fn resolve(
  proxies: TrustedProxies,
  peer peer: String,
  forwarded_for forwarded_for: String,
) -> String {
  case is_trusted(proxies, peer) {
    False -> peer
    True ->
      forwarded_for
      |> string.split(",")
      |> list.map(string.trim)
      |> list.filter(fn(hop) { hop != "" })
      |> list.reverse
      |> nearest_untrusted(proxies, _, peer)
  }
}

/// The headers the application sees for a request that arrived from `peer`:
/// the client address is set from the connection (whatever the client sent
/// under that name is discarded) and the trace context of untrusted peers is
/// dropped.
pub fn rewrite_headers(
  headers: List(#(String, String)),
  proxies: TrustedProxies,
  peer: String,
) -> List(#(String, String)) {
  let forwarded_for =
    list.key_find(headers, "x-forwarded-for") |> result.unwrap("")
  let dropped = case is_trusted(proxies, peer) {
    True -> [http_request.client_ip_header]
    False -> [http_request.client_ip_header, ..trace_headers]
  }
  [
    #(http_request.client_ip_header, resolve(proxies, peer:, forwarded_for:)),
    ..list.filter(headers, fn(header) { !list.contains(dropped, header.0) })
  ]
}

// Walks the hops from the nearest one. `last` is the latest address known to
// be real: an entry that is not an address ends the walk there.
fn nearest_untrusted(
  proxies: TrustedProxies,
  hops: List(String),
  last: String,
) -> String {
  case hops {
    [] -> last
    [hop, ..rest] ->
      case is_address(hop), is_trusted(proxies, hop) {
        False, _ -> last
        True, True -> nearest_untrusted(proxies, rest, hop)
        True, False -> hop
      }
  }
}
