import gleam/bool
import gleam/result
import gleam/time/timestamp
import modules/auth/application/dto.{type ResetPasswordInput}
import modules/auth/application/unit_of_work.{type UnitOfWork}
import modules/auth/domain/errors
import modules/auth/domain/password_reset_token
import modules/auth/domain/tokens
import shared/domain/error.{type AppError}

/// Sets a new password with the emailed token. Whoever had access before is
/// locked out: every refresh token of the user is revoked, the access tokens
/// stop being accepted and the other pending reset tokens die. The token
/// arrived by email, so it also confirms the address.
pub fn execute(
  in_tx: UnitOfWork(Nil),
  input: ResetPasswordInput,
) -> Result(Nil, AppError) {
  use <- bool.guard(
    input.token == "" || input.new_password == "",
    Error(errors.missing_reset_fields()),
  )
  let now = timestamp.system_time()

  use stores <- in_tx
  use locked <- result.try(
    stores.verifications.lock_password_reset_token(tokens.hash_token(
      input.token,
    ))
    |> result.map_error(fn(err) {
      case error.is_not_found(err) {
        True -> errors.invalid_or_expired_verification_token()
        False -> err
      }
    }),
  )
  use consumed <- result.try(password_reset_token.consume(locked, now))
  let user_id = password_reset_token.user_id(consumed)
  use _ <- result.try(stores.verifications.save_password_reset_token(consumed))
  use _ <- result.try(stores.accounts.reset_password(
    user_id,
    input.new_password,
  ))
  use _ <- result.try(stores.accounts.confirm_email(user_id))
  use _ <- result.try(stores.verifications.invalidate_password_reset_tokens(
    user_id,
    now,
  ))
  stores.refresh_tokens.revoke_all_for_user(user_id, now)
}
