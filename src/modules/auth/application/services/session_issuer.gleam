import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/time/timestamp.{type Timestamp}
import modules/auth/application/dto.{
  type ClientInfo, type TokensOutput, TokensOutput,
}
import modules/auth/domain/refresh_token.{type RefreshToken, RefreshTokenParams}
import modules/auth/domain/refresh_token_repository.{type RefreshTokenRepository}
import modules/auth/domain/token_provider.{type TokenProvider}
import modules/auth/domain/tokens.{TokenIdentity}
import modules/users/contract/accounts.{type Account}
import shared/domain/error.{type AppError}

pub fn issue(
  tokens: TokenProvider,
  refresh_tokens: RefreshTokenRepository,
  account: Account,
  client: ClientInfo,
  previous: Option(RefreshToken),
  now: Timestamp,
) -> Result(TokensOutput, AppError) {
  let issued =
    tokens.issue(TokenIdentity(
      user_id: account.id,
      email: account.email,
      admin: account.admin,
      email_verified: account.email_verified,
      token_version: account.token_version,
    ))

  let params =
    RefreshTokenParams(
      user_id: account.id,
      user_email: account.email,
      device_id: client.device_id,
      jti: issued.refresh_token_id,
      raw_token: issued.refresh_token,
      expires_at: issued.refresh_expires_at,
      user_agent: client.user_agent,
      ip_address: client.ip_address,
    )
  let tracked = case previous {
    Some(previous) -> refresh_token.successor(previous, params, now)
    None -> refresh_token.issue(params, now)
  }

  use _ <- result.map(refresh_tokens.add(tracked))
  TokensOutput(
    access_token: issued.access_token,
    refresh_token: issued.refresh_token,
    expires_in: issued.access_expires_in_seconds,
  )
}
