import gleam/bool
import gleam/result
import gleam/time/timestamp
import modules/auth/application/dto.{type ForgotPasswordInput}
import modules/auth/domain/errors
import modules/auth/domain/password_reset_token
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
  )
}

pub fn execute(
  deps: Deps,
  input: ForgotPasswordInput,
) -> Result(Nil, AppError) {
  use <- bool.guard(input.email == "", Error(errors.missing_forgot_email()))

  case deps.accounts.get_by_email(input.email) {
    Error(err) ->
      case error.is_not_found(err) {
        True -> Ok(Nil)
        False -> Error(err)
      }
    Ok(account) -> {
      let reset_token = tokens.new_secure_token()
      use _ <- result.try(
        deps.verifications.add_password_reset_token(password_reset_token.create(
          account.id,
          account.email,
          reset_token,
          timestamp.system_time(),
        )),
      )
      deps.mailer.send_password_reset(
        Recipient(name: account.name, email: account.email),
        reset_token,
      )
      |> result.map_error(errors.failed_to_send_reset_email)
    }
  }
}
