import gleam/bool
import gleam/float
import gleam/result
import gleam/time/duration
import gleam/time/timestamp
import modules/auth/application/dto.{type LogoutInput}
import modules/auth/domain/errors
import modules/auth/domain/refresh_token_repository.{type RefreshTokenRepository}
import modules/auth/domain/token_blacklist.{type TokenBlacklist}
import modules/users/contract/accounts.{type Accounts}
import shared/domain/error.{type AppError}

pub type Deps {
  Deps(
    blacklist: TokenBlacklist,
    refresh_tokens: RefreshTokenRepository,
    accounts: Accounts,
  )
}

/// Ends every session of the user: the presented access token is blacklisted,
/// the refresh tokens are revoked and the access tokens of the other devices
/// stop being accepted (the account moves to a new session generation).
pub fn execute(deps: Deps, input: LogoutInput) -> Result(Nil, AppError) {
  use <- bool.guard(
    input.user_id <= 0 || input.token_id == "",
    Error(errors.missing_logout_fields()),
  )
  let now = timestamp.system_time()

  let ttl_seconds =
    timestamp.difference(now, input.token_expires_at)
    |> duration.to_seconds
    |> float.ceiling
    |> float.truncate
  use _ <- result.try(case ttl_seconds > 0 {
    True ->
      deps.blacklist.revoke(input.token_id, ttl_seconds)
      |> result.map_error(errors.failed_to_blacklist_token)
    False -> Ok(Nil)
  })

  use _ <- result.try(deps.refresh_tokens.revoke_all_for_user(
    input.user_id,
    now,
  ))
  deps.accounts.revoke_sessions(input.user_id)
}
