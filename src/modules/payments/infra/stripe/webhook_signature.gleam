//// The `Stripe-Signature` scheme: `t=<unix seconds>,v1=<hex HMAC-SHA256>`
//// where the HMAC (keyed with the webhook secret) covers `<t>.<raw body>`.
//// Events older than the tolerance are rejected, as the Stripe SDKs do.

import gleam/bit_array
import gleam/bool
import gleam/crypto
import gleam/int
import gleam/list
import gleam/result
import gleam/string

pub const tolerance_seconds = 300

/// Verifies `header` over the raw `payload` at `now` (unix seconds).
pub fn verify(
  payload: BitArray,
  header: String,
  secret: String,
  now: Int,
) -> Result(Nil, String) {
  use <- bool.guard(
    secret == "",
    Error("stripe: STRIPE_WEBHOOK_SECRET is not configured"),
  )
  let pairs =
    string.split(header, ",")
    |> list.filter_map(fn(pair) { string.split_once(string.trim(pair), "=") })
  let signatures =
    list.filter_map(pairs, fn(pair) {
      case pair {
        #("v1", signature) -> Ok(string.lowercase(signature))
        _ -> Error(Nil)
      }
    })
  use timestamp <- result.try(
    list.key_find(pairs, "t")
    |> result.try(int.parse)
    |> result.replace_error(
      "stripe: unable to extract timestamp and signatures from header",
    ),
  )
  use <- bool.guard(
    signatures == [],
    Error("stripe: no v1 signature in header"),
  )

  let expected = <<sign(payload, secret, timestamp):utf8>>
  use <- bool.guard(
    !list.any(signatures, fn(signature) {
      crypto.secure_compare(<<signature:utf8>>, expected)
    }),
    Error("stripe: no signature matches the payload"),
  )
  use <- bool.guard(
    now - timestamp > tolerance_seconds,
    Error("stripe: timestamp outside the tolerance zone"),
  )
  Ok(Nil)
}

/// A valid header for `payload` signed at `timestamp`, like the Stripe SDKs'
/// `generateTestHeaderString`. For tests and local tooling.
pub fn header(payload: BitArray, secret: String, timestamp: Int) -> String {
  "t=" <> int.to_string(timestamp) <> ",v1=" <> sign(payload, secret, timestamp)
}

fn sign(payload: BitArray, secret: String, timestamp: Int) -> String {
  <<int.to_string(timestamp):utf8, ".":utf8, payload:bits>>
  |> crypto.hmac(crypto.Sha256, <<secret:utf8>>)
  |> bit_array.base16_encode
  |> string.lowercase
}
