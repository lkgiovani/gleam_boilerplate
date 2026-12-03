import gleam/bool
import gleam/int
import gleam/option.{None}
import gleam/result
import gleam/time/timestamp
import modules/auth/application/dto.{
  type LoginInput, type SessionOutput, SessionOutput,
}
import modules/auth/application/services/ensure_not_blocked.{ensure_not_blocked}
import modules/auth/application/services/session_issuer
import modules/auth/domain/errors
import modules/auth/domain/refresh_token_repository.{type RefreshTokenRepository}
import modules/auth/domain/token_provider.{type TokenProvider}
import modules/security/contract/security.{type BlockChecker}
import modules/users/contract/accounts.{type Accounts}
import shared/domain/error.{type AppError}

pub type Deps {
  Deps(
    accounts: Accounts,
    blocks: BlockChecker,
    tokens: TokenProvider,
    refresh_tokens: RefreshTokenRepository,
    /// Whether an account must confirm its email before it can sign in.
    require_email_verification: Bool,
    log_warning: fn(String) -> Nil,
  )
}

pub fn execute(
  deps: Deps,
  input: LoginInput,
) -> Result(SessionOutput, AppError) {
  use <- bool.guard(
    input.email == "" || input.password == "",
    Error(errors.missing_credentials()),
  )
  use account <- result.try(deps.accounts.authenticate(
    input.email,
    input.password,
  ))
  use <- bool.guard(
    deps.require_email_verification && !account.email_verified,
    Error(errors.email_not_verified()),
  )
  use _ <- result.try(ensure_not_blocked(deps.blocks, account.id))

  let now = timestamp.system_time()
  use issued <- result.map(session_issuer.issue(
    deps.tokens,
    deps.refresh_tokens,
    account,
    input.client,
    None,
    now,
  ))

  case deps.accounts.record_access(account.id, now) {
    Ok(Nil) -> Nil
    Error(err) ->
      deps.log_warning(
        "failed to update last access time user_id="
        <> int.to_string(account.id)
        <> " err="
        <> err.message,
      )
  }

  SessionOutput(account:, tokens: issued)
}
