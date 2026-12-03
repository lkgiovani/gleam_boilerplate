import gleam/bit_array
import gleam/crypto
import gleam/string
import gleam/time/timestamp.{type Timestamp}

pub type TokenIdentity {
  TokenIdentity(
    user_id: Int,
    email: String,
    admin: Bool,
    email_verified: Bool,
    /// The session generation of the user when the token is issued.
    token_version: Int,
  )
}

pub type TokenClaims {
  TokenClaims(
    user_id: Int,
    email: String,
    admin: Bool,
    email_verified: Bool,
    token_version: Int,
    token_id: String,
    expires_at: Timestamp,
  )
}

pub type RefreshClaims {
  RefreshClaims(user_id: Int, token_id: String)
}

pub type IssuedTokens {
  IssuedTokens(
    access_token: String,
    access_expires_in_seconds: Int,
    refresh_token: String,
    refresh_token_id: String,
    refresh_expires_at: Timestamp,
  )
}

pub fn hash_token(raw: String) -> String {
  crypto.hash(crypto.Sha256, <<raw:utf8>>) |> hex
}

pub fn new_id() -> String {
  let assert <<a:bits-size(48), _:size(4), b:bits-size(12), _:size(2), c:bits>> =
    crypto.strong_random_bytes(16)
  let id = hex(<<a:bits, 4:size(4), b:bits, 2:size(2), c:bits>>)
  string.slice(id, 0, 8)
  <> "-"
  <> string.slice(id, 8, 4)
  <> "-"
  <> string.slice(id, 12, 4)
  <> "-"
  <> string.slice(id, 16, 4)
  <> "-"
  <> string.slice(id, 20, 12)
}

pub fn new_secure_token() -> String {
  crypto.strong_random_bytes(32) |> hex
}

fn hex(bits: BitArray) -> String {
  bits |> bit_array.base16_encode |> string.lowercase
}
