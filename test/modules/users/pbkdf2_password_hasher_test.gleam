import gleam/string
import modules/users/infra/providers/pbkdf2_password_hasher

pub fn hash_and_match_test() {
  let hasher = pbkdf2_password_hasher.new(1000)
  let assert Ok(hash) = hasher.hash("correct horse")

  assert string.starts_with(hash, "pbkdf2_sha256$1000$")
  assert hasher.matches(hash, "correct horse")
  assert !hasher.matches(hash, "wrong horse")
}

pub fn same_password_gets_a_different_salt_test() {
  let hasher = pbkdf2_password_hasher.new(1000)
  let assert Ok(first) = hasher.hash("correct horse")
  let assert Ok(second) = hasher.hash("correct horse")

  assert first != second
}

pub fn malformed_or_foreign_hashes_never_match_test() {
  let hasher = pbkdf2_password_hasher.new(1000)

  assert !hasher.matches(
    "$2b$12$R9h/cIPz0gi.URNNX3kh2OPST9/PgBkqquzi.Ss7KIUgO2t0jWMUW",
    "anything",
  )
  assert !hasher.matches("pbkdf2_sha256$0$AAAA$AAAA", "anything")
  assert !hasher.matches("", "anything")
}
