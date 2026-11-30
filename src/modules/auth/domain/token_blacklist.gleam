pub type TokenBlacklist {
  TokenBlacklist(
    revoke: fn(String, Int) -> Result(Nil, String),
    is_revoked: fn(String) -> Result(Bool, String),
  )
}
