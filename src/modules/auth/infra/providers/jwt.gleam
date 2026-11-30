import gleam/bit_array
import gleam/bool
import gleam/crypto
import gleam/dynamic/decode.{type Decoder}
import gleam/float
import gleam/json.{type Json}
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string

pub type JwtError {
  Malformed
  UnsupportedAlgorithm
  InvalidSignature
  InvalidClaims
  TokenExpired
  NotYetValid
  WrongIssuer
}

const header = "{\"alg\":\"HS256\",\"typ\":\"JWT\"}"

pub fn sign(claims: List(#(String, Json)), secret: String) -> String {
  let payload = json.object(claims) |> json.to_string
  let signing_input = encode(<<header:utf8>>) <> "." <> encode(<<payload:utf8>>)
  signing_input <> "." <> encode(signature(signing_input, secret))
}

pub fn verify(
  token: String,
  secret secret: String,
  issuer issuer: String,
  now now: Int,
  claims claims: Decoder(a),
) -> Result(a, JwtError) {
  use #(header_part, payload_part, signature_part) <- result.try(
    case string.split(token, ".") {
      [header, payload, signature] -> Ok(#(header, payload, signature))
      _ -> Error(Malformed)
    },
  )

  use header_bits <- result.try(decode_part(header_part))
  use algorithm <- result.try(
    json.parse_bits(header_bits, decode.at(["alg"], decode.string))
    |> result.replace_error(Malformed),
  )
  use <- bool.guard(algorithm != "HS256", Error(UnsupportedAlgorithm))

  use given <- result.try(decode_part(signature_part))
  let expected = signature(header_part <> "." <> payload_part, secret)
  use <- bool.guard(
    !crypto.secure_compare(given, expected),
    Error(InvalidSignature),
  )

  use payload <- result.try(decode_part(payload_part))
  use registered <- result.try(
    json.parse_bits(payload, registered_decoder())
    |> result.replace_error(InvalidClaims),
  )
  use <- bool.guard(registered.expires_at <= now, Error(TokenExpired))
  use <- bool.guard(
    option.unwrap(registered.not_before, now) > now,
    Error(NotYetValid),
  )
  use <- bool.guard(registered.issuer != Some(issuer), Error(WrongIssuer))

  json.parse_bits(payload, claims) |> result.replace_error(InvalidClaims)
}

pub fn numeric_date() -> Decoder(Int) {
  decode.one_of(decode.int, [decode.float |> decode.map(float.truncate)])
}

type Registered {
  Registered(expires_at: Int, not_before: Option(Int), issuer: Option(String))
}

fn registered_decoder() -> Decoder(Registered) {
  use expires_at <- decode.field("exp", numeric_date())
  use not_before <- decode.optional_field(
    "nbf",
    None,
    decode.map(numeric_date(), Some),
  )
  use issuer <- decode.optional_field(
    "iss",
    None,
    decode.map(decode.string, Some),
  )
  decode.success(Registered(expires_at:, not_before:, issuer:))
}

fn signature(signing_input: String, secret: String) -> BitArray {
  crypto.hmac(<<signing_input:utf8>>, crypto.Sha256, <<secret:utf8>>)
}

fn encode(bits: BitArray) -> String {
  bit_array.base64_url_encode(bits, False)
}

fn decode_part(part: String) -> Result(BitArray, JwtError) {
  bit_array.base64_url_decode(part) |> result.replace_error(Malformed)
}
