pub type PasswordHasher {
  PasswordHasher(
    hash: fn(String) -> Result(String, String),
    matches: fn(String, String) -> Bool,
  )
}
