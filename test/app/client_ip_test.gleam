import app/client_ip
import gleam/list

pub fn without_trusted_proxies_the_peer_is_the_client_test() {
  let none = client_ip.none()
  assert client_ip.resolve(none, peer: "203.0.113.9", forwarded_for: "1.2.3.4")
    == "203.0.113.9"
}

pub fn behind_a_trusted_proxy_the_nearest_untrusted_hop_is_the_client_test() {
  let assert Ok(proxies) = client_ip.parse("10.0.0.0/8, 172.18.0.2")
  assert client_ip.resolve(
      proxies,
      peer: "10.1.2.3",
      forwarded_for: "6.6.6.6, 198.51.100.7, 172.18.0.2",
    )
    == "198.51.100.7"
  // A peer outside the list is never believed.
  assert client_ip.resolve(
      proxies,
      peer: "198.51.100.8",
      forwarded_for: "1.1.1.1",
    )
    == "198.51.100.8"
  // Garbage in the header stops the walk at the last real address.
  assert client_ip.resolve(
      proxies,
      peer: "10.0.0.1",
      forwarded_for: "not-an-ip",
    )
    == "10.0.0.1"
}

pub fn the_list_accepts_ipv6_and_rejects_garbage_test() {
  let assert Ok(proxies) = client_ip.parse("::1, fd00::/8")
  assert client_ip.is_trusted(proxies, "::1")
  assert client_ip.is_trusted(proxies, "fd12::5")
  assert !client_ip.is_trusted(proxies, "2001:db8::1")
  let assert Error(_) = client_ip.parse("10.0.0.0/33")
  let assert Error(_) = client_ip.parse("proxy.internal")
}

pub fn a_client_cannot_set_its_own_address_or_trace_test() {
  let headers = [
    #("x-client-ip", "1.1.1.1"),
    #("traceparent", "00-abc-def-01"),
    #("accept", "*/*"),
  ]
  let rewritten =
    client_ip.rewrite_headers(headers, client_ip.none(), "203.0.113.9")
  assert list.key_find(rewritten, "x-client-ip") == Ok("203.0.113.9")
  assert list.key_find(rewritten, "traceparent") == Error(Nil)
  assert list.key_find(rewritten, "accept") == Ok("*/*")
}
