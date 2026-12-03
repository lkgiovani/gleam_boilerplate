import gleam/bool
import gleam/int
import gleam/result
import gleam/time/timestamp
import modules/auth/application/dto.{type ResendVerificationInput}
import modules/auth/domain/email_verification_token
import modules/auth/domain/errors
import modules/auth/domain/tokens
import modules/auth/domain/verification_mailer.{
  type VerificationMailer, Recipient,
}
import modules/auth/domain/verification_token_repository.{
  type VerificationTokenRepository,
}
import modules/users/contract/accounts.{type Accounts}
import shared/domain/error.{type AppError}

pub type Deps {
  Deps(
    accounts: Accounts,
    verifications: VerificationTokenRepository,
    mailer: VerificationMailer,
    log_warning: fn(String) -> Nil,
  )
}

/// Emails a new confirmation link when the account exists and is not
/// confirmed yet. The answer never tells which case it was. A new link
/// replaces the pending ones.
pub fn execute(
  deps: Deps,
  input: ResendVerificationInput,
) -> Result(Nil, AppError) {
  use <- bool.guard(input.email == "", Error(errors.missing_forgot_email()))

  case deps.accounts.get_by_email(input.email) {
    Error(err) ->
      case error.is_not_found(err) {
        True -> Ok(Nil)
        False -> Error(err)
      }
    Ok(account) -> {
      use <- bool.guard(!account.active || account.email_verified, Ok(Nil))
      let now = timestamp.system_time()
      let confirmation_token = tokens.new_secure_token()
      use _ <- result.try(deps.verifications.invalidate_email_tokens(
        account.id,
        now,
      ))
      use _ <- result.map(
        deps.verifications.add_email_token(email_verification_token.create(
          account.id,
          account.email,
          confirmation_token,
          now,
        )),
      )
      case
        deps.mailer.send_email_confirmation(
          Recipient(name: account.name, email: account.email),
          confirmation_token,
        )
      {
        Ok(Nil) -> Nil
        Error(reason) ->
          deps.log_warning(
            "failed to send verification email user_id="
            <> int.to_string(account.id)
            <> " err="
            <> reason,
          )
      }
    }
  }
}
