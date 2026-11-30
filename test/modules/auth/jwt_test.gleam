import gleam/dynamic/decode
import gleam/json
import gleam/string
import modules/auth/infra/providers/jwt

const secret = "test-secret-with-at-least-32-characters"

const issuer = "saas-boilerplate"

const now = 1_800_000_000

fn token(exp: Int, iss: String) -> String {
  jwt.sign(
    [
      #("user_id", json.int(7)),
      #("iss", json.string(iss)),
      #("exp", json.int(exp)),
    ],
    secret,
  )
}

fn verify(token: String) -> Result(Int, jwt.JwtError) {
  jwt.verify(
    token,
    secret:,
    issuer:,
    now:,
    claims: decode.at(["user_id"], decode.int),
  )
}

pub fn round_trip_test() {
  assert verify(token(now + 60, issuer)) == Ok(7)
}

pub fn expired_test() {
  assert verify(token(now, issuer)) == Error(jwt.TokenExpired)
}

pub fn wrong_issuer_test() {
  assert verify(token(now + 60, "someone-else")) == Error(jwt.WrongIssuer)
}

pub fn tampered_payload_test() {
  let assert [header, _, signature] = string.split(token(now + 60, issuer), ".")
  let assert [_, payload, _] =
    string.split(
      jwt.sign([#("user_id", json.int(1)), #("exp", json.int(now + 60))], "x"),
      ".",
    )

  assert verify(header <> "." <> payload <> "." <> signature)
    == Error(jwt.InvalidSignature)
}

pub fn alg_none_is_rejected_test() {
  assert verify("eyJhbGciOiJub25lIn0.eyJ1c2VyX2lkIjo3fQ.")
    == Error(jwt.UnsupportedAlgorithm)
}

pub fn malformed_test() {
  assert verify("abc") == Error(jwt.Malformed)
}

pub fn signature_from_another_implementation_test() {
  let sample =
    "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTY3ODkwIiwibmFtZSI6IkpvaG4gRG9lIiwiaWF0IjoxNTE2MjM5MDIyfQ.SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c"

  assert jwt.verify(
      sample,
      secret: "your-256-bit-secret",
      issuer:,
      now:,
      claims: decode.success(Nil),
    )
    == Error(jwt.InvalidClaims)
}
