import gleam/bool
import gleam/int
import gleam/option.{None, Some}
import gleam/result
import gleam/time/timestamp.{type Timestamp}
import modules/auth/application/dto.{
  type ClientInfo, type RefreshTokenInput, type TokensOutput,
}
import modules/auth/application/services/ensure_not_blocked.{ensure_not_blocked}
import modules/auth/application/services/session_issuer
import modules/auth/application/unit_of_work.{type Stores, type UnitOfWork}
import modules/auth/domain/errors
import modules/auth/domain/refresh_token.{type RefreshToken}
import modules/auth/domain/token_provider.{type TokenProvider}
import modules/auth/domain/tokens.{type RefreshClaims}
import modules/security/contract/security.{
  type ActivityReporter, type BlockChecker, Activity,
}
import modules/users/contract/accounts.{type Accounts}
import shared/domain/error.{type AppError}

pub type Deps {
  Deps(
    in_tx: UnitOfWork(Exchange),
    accounts: Accounts,
    blocks: BlockChecker,
    reporter: ActivityReporter,
    tokens: TokenProvider,
    /// Whether an account must confirm its email before it can hold a session.
    require_email_verification: Bool,
    log_warning: fn(String) -> Nil,
  )
}

pub type Exchange {
  Rotated(TokensOutput)
  Replayed(user_id: Int, family_id: String)
  /// The account may no longer hold a session: its refresh tokens were
  /// revoked and the caller gets `reason`.
  Denied(reason: AppError)
}

pub fn execute(
  deps: Deps,
  input: RefreshTokenInput,
) -> Result(TokensOutput, AppError) {
  use <- bool.guard(
    input.refresh_token == "",
    Error(errors.missing_refresh_token()),
  )
  use claims <- result.try(
    deps.tokens.validate_refresh_token(input.refresh_token)
    |> result.replace_error(errors.invalid_refresh_token()),
  )
  let now = timestamp.system_time()

  use exchange <- result.try(
    deps.in_tx(fn(stores) { exchange(deps, stores, input, claims, now) }),
  )

  case exchange {
    Rotated(tokens) -> Ok(tokens)
    Replayed(user_id:, family_id:) -> {
      report_replay(deps, user_id, family_id, input.client)
      Error(errors.token_reuse_detected())
    }
    Denied(reason:) -> Error(reason)
  }
}

fn exchange(
  deps: Deps,
  stores: Stores,
  input: RefreshTokenInput,
  claims: RefreshClaims,
  now: Timestamp,
) -> Result(Exchange, AppError) {
  use stored <- result.try(lock(stores, tokens.hash_token(input.refresh_token)))

  case refresh_token.consume(stored, now) {
    Error(err) ->
      case refresh_token.replay_detected(stored) {
        True -> {
          let family_id = refresh_token.family_id(stored)
          use _ <- result.map(stores.refresh_tokens.revoke_family(
            family_id,
            now,
          ))
          Replayed(user_id: refresh_token.user_id(stored), family_id:)
        }
        False -> Error(err)
      }
    Ok(consumed) -> {
      use account <- result.try(account(stores.accounts, claims.user_id))
      use <- bool.lazy_guard(!account.active, fn() {
        // A disabled account loses its sessions for good.
        use _ <- result.map(stores.refresh_tokens.revoke_all_for_user(
          account.id,
          now,
        ))
        Denied(errors.account_disabled())
      })
      use <- bool.guard(
        deps.require_email_verification && !account.email_verified,
        Error(errors.email_not_verified()),
      )
      use _ <- result.try(ensure_not_blocked(deps.blocks, account.id))
      use _ <- result.try(
        stores.refresh_tokens.save(consumed)
        |> result.map_error(errors.failed_to_rotate_token),
      )
      session_issuer.issue(
        deps.tokens,
        stores.refresh_tokens,
        account,
        input.client,
        Some(consumed),
        now,
      )
      |> result.map(Rotated)
    }
  }
}

fn lock(stores: Stores, token_hash: String) -> Result(RefreshToken, AppError) {
  stores.refresh_tokens.lock_by_token_hash(token_hash)
  |> result.map_error(fn(err) {
    case error.is_not_found(err) {
      True -> errors.refresh_token_not_found()
      False -> err
    }
  })
}

fn account(
  accounts: Accounts,
  user_id: Int,
) -> Result(accounts.Account, AppError) {
  accounts.get(user_id)
  |> result.map_error(fn(err) {
    case error.is_not_found(err) {
      True -> errors.user_not_found_for_auth()
      False -> err
    }
  })
}

fn report_replay(
  deps: Deps,
  user_id: Int,
  family_id: String,
  client: ClientInfo,
) -> Nil {
  deps.log_warning(
    "refresh token replay detected, family revoked user_id="
    <> int.to_string(user_id)
    <> " family_id="
    <> family_id,
  )

  let activity =
    Activity(
      user_id:,
      user_is_admin: deps.accounts.get(user_id)
        |> result.map(fn(account) { account.admin })
        |> result.unwrap(False),
      activity_type: security.UnauthorizedAccess,
      severity: security.Critical,
      endpoint: "auth.refresh_token",
      ip_address: none_if_empty(client.ip_address),
      user_agent: none_if_empty(client.user_agent),
    )

  case deps.reporter.report(activity) {
    Ok(Nil) -> Nil
    Error(err) ->
      deps.log_warning(
        "failed to report refresh token replay user_id="
        <> int.to_string(user_id)
        <> " err="
        <> err.message,
      )
  }
}

fn none_if_empty(value: String) -> option.Option(String) {
  case value {
    "" -> None
    value -> Some(value)
  }
}
