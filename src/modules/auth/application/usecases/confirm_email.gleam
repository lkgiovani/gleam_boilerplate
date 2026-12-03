import gleam/bool
import gleam/result
import gleam/time/timestamp
import modules/auth/application/dto.{type ConfirmEmailInput}
import modules/auth/application/unit_of_work.{type UnitOfWork}
import modules/auth/domain/email_verification_token
import modules/auth/domain/errors
import modules/auth/domain/tokens
import shared/domain/error.{type AppError}

pub fn execute(
  in_tx: UnitOfWork(Nil),
  input: ConfirmEmailInput,
) -> Result(Nil, AppError) {
  use <- bool.guard(input.token == "", Error(errors.missing_token()))
  let now = timestamp.system_time()

  use stores <- in_tx
  use locked <- result.try(
    stores.verifications.lock_email_token(tokens.hash_token(input.token))
    |> result.map_error(not_found_as_invalid),
  )
  use consumed <- result.try(email_verification_token.consume(locked, now))
  use _ <- result.try(stores.verifications.save_email_token(consumed))
  stores.accounts.confirm_email(email_verification_token.user_id(consumed))
}

fn not_found_as_invalid(err: AppError) -> AppError {
  case error.is_not_found(err) {
    True -> errors.invalid_or_expired_verification_token()
    False -> err
  }
}
