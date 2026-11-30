import gleam/bool
import gleam/result
import gleam/time/timestamp
import modules/auth/application/dto.{type ResetPasswordInput}
import modules/auth/application/unit_of_work.{type UnitOfWork}
import modules/auth/domain/errors
import modules/auth/domain/password_reset_token
import shared/domain/error.{type AppError}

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
    stores.verifications.lock_password_reset_token(input.token)
    |> result.map_error(fn(err) {
      case error.is_not_found(err) {
        True -> errors.invalid_or_expired_verification_token()
        False -> err
      }
    }),
  )
  use consumed <- result.try(password_reset_token.consume(locked, now))
  use _ <- result.try(stores.verifications.save_password_reset_token(consumed))
  stores.accounts.reset_password(
    password_reset_token.user_id(consumed),
    input.new_password,
  )
}
