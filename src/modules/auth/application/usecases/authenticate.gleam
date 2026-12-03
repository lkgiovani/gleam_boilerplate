import gleam/bool
import gleam/result
import modules/auth/application/dto.{type AuthenticateInput}
import modules/auth/application/services/ensure_not_blocked.{ensure_not_blocked}
import modules/auth/domain/errors
import modules/auth/domain/token_blacklist.{type TokenBlacklist}
import modules/auth/domain/token_provider.{type TokenProvider}
import modules/auth/domain/tokens.{type TokenClaims, TokenClaims}
import modules/security/contract/security.{type BlockChecker}
import modules/users/contract/accounts.{type Accounts}
import shared/domain/error.{type AppError}

pub type Deps {
  Deps(
    tokens: TokenProvider,
    blacklist: TokenBlacklist,
    blocks: BlockChecker,
    accounts: Accounts,
  )
}

/// Validates an access token against the account as it is now. The token only
/// proves who the caller is: whether the account is active, an administrator
/// or still in the session generation the token was issued for is read from
/// the account, never trusted from the claims.
pub fn execute(
  deps: Deps,
  input: AuthenticateInput,
) -> Result(TokenClaims, AppError) {
  use <- bool.guard(
    input.access_token == "",
    Error(errors.missing_auth_token()),
  )
  use claims <- result.try(
    deps.tokens.validate_access_token(input.access_token)
    |> result.replace_error(errors.invalid_or_expired_auth_token()),
  )
  use revoked <- result.try(
    deps.blacklist.is_revoked(claims.token_id)
    |> result.map_error(errors.failed_to_check_blacklist),
  )
  use <- bool.guard(revoked, Error(errors.token_revoked()))
  use account <- result.try(
    deps.accounts.get(claims.user_id)
    |> result.map_error(fn(err) {
      case error.is_not_found(err) {
        True -> errors.user_not_found_for_auth()
        False -> err
      }
    }),
  )
  use <- bool.guard(!account.active, Error(errors.account_disabled()))
  use <- bool.guard(
    account.token_version != claims.token_version,
    Error(errors.token_revoked()),
  )
  use _ <- result.map(ensure_not_blocked(deps.blocks, claims.user_id))
  TokenClaims(
    ..claims,
    email: account.email,
    admin: account.admin,
    email_verified: account.email_verified,
  )
}
