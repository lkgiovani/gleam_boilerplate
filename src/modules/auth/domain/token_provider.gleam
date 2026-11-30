import modules/auth/domain/tokens.{
  type IssuedTokens, type RefreshClaims, type TokenClaims, type TokenIdentity,
}

pub type TokenProvider {
  TokenProvider(
    issue: fn(TokenIdentity) -> IssuedTokens,
    validate_access_token: fn(String) -> Result(TokenClaims, Nil),
    validate_refresh_token: fn(String) -> Result(RefreshClaims, Nil),
  )
}
