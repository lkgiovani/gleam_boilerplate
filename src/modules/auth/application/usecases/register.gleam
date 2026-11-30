import gleam/bool
import gleam/int
import gleam/option.{None}
import gleam/result
import gleam/time/timestamp
import modules/auth/application/dto.{
  type RegisterInput, type SessionOutput, SessionOutput,
}
import modules/auth/application/services/session_issuer
import modules/auth/application/unit_of_work.{type UnitOfWork}
import modules/auth/domain/email_verification_token
import modules/auth/domain/errors
import modules/auth/domain/token_provider.{type TokenProvider}
import modules/auth/domain/tokens
import modules/auth/domain/verification_mailer.{
  type VerificationMailer, Recipient,
}
import modules/users/contract/accounts.{RegisterAccountInput}
import shared/domain/error.{type AppError}

pub type Deps {
  Deps(
    in_tx: UnitOfWork(SessionOutput),
    tokens: TokenProvider,
    mailer: VerificationMailer,
    log_warning: fn(String) -> Nil,
  )
}

pub fn execute(
  deps: Deps,
  input: RegisterInput,
) -> Result(SessionOutput, AppError) {
  use <- bool.guard(
    input.name == "" || input.email == "" || input.password == "",
    Error(errors.missing_registration_fields()),
  )
  let confirmation_token = tokens.new_secure_token()
  let now = timestamp.system_time()

  use session <- result.try(
    deps.in_tx(fn(stores) {
      use account <- result.try(
        stores.accounts.register(RegisterAccountInput(
          name: input.name,
          email: input.email,
          password: input.password,
        )),
      )
      use issued <- result.try(session_issuer.issue(
        deps.tokens,
        stores.refresh_tokens,
        account,
        input.client,
        None,
        now,
      ))
      use _ <- result.map(
        stores.verifications.add_email_token(email_verification_token.create(
          account.id,
          account.email,
          confirmation_token,
          now,
        )),
      )
      SessionOutput(account:, tokens: issued)
    }),
  )

  case
    deps.mailer.send_email_confirmation(
      Recipient(name: session.account.name, email: session.account.email),
      confirmation_token,
    )
  {
    Ok(Nil) -> Nil
    Error(reason) ->
      deps.log_warning(
        "failed to send verification email user_id="
        <> int.to_string(session.account.id)
        <> " err="
        <> reason,
      )
  }

  Ok(session)
}
