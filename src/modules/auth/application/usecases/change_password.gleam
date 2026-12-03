import gleam/bool
import gleam/result
import gleam/time/timestamp
import modules/auth/application/dto.{type ChangePasswordInput}
import modules/auth/application/unit_of_work.{type UnitOfWork}
import modules/auth/domain/errors
import shared/domain/error.{type AppError}

/// Changes the password and ends every session of the user: the refresh
/// tokens are revoked, the access tokens stop being accepted (the account
/// moves to a new session generation) and pending reset tokens die.
pub fn execute(
  in_tx: UnitOfWork(Nil),
  input: ChangePasswordInput,
) -> Result(Nil, AppError) {
  use <- bool.guard(
    input.current_password == "" || input.new_password == "",
    Error(errors.missing_password_fields()),
  )
  let now = timestamp.system_time()

  use stores <- in_tx
  use _ <- result.try(stores.accounts.change_password(
    input.user_id,
    input.current_password,
    input.new_password,
  ))
  use _ <- result.try(stores.verifications.invalidate_password_reset_tokens(
    input.user_id,
    now,
  ))
  stores.refresh_tokens.revoke_all_for_user(input.user_id, now)
}
