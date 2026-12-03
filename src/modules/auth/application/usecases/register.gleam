import gleam/bool
import gleam/int
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/time/timestamp
import modules/auth/application/dto.{
  type RegisterInput, type RegisterOutput, type TokensOutput, SessionOpened,
  SessionOutput, VerificationPending,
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
import modules/users/contract/accounts.{type Account, RegisterAccountInput}
import shared/domain/error.{type AppError}

pub type Deps {
  Deps(
    in_tx: UnitOfWork(Registration),
    tokens: TokenProvider,
    mailer: VerificationMailer,
    /// Whether an account must confirm its email before it gets a session.
    require_email_verification: Bool,
    log_warning: fn(String) -> Nil,
  )
}

/// What the registration transaction did.
pub type Registration {
  Created(account: Account, tokens: Option(TokensOutput))
  /// The email already has an account: nothing was created.
  AlreadyRegistered
}

/// Creates a local account and emails the confirmation link.
///
/// When the email must be confirmed first, no session is opened: whoever
/// registers an address cannot use the account before proving they read its
/// mailbox. In that mode a taken email gets the same answer as a free one, so
/// registering never tells which emails have an account.
pub fn execute(
  deps: Deps,
  input: RegisterInput,
) -> Result(RegisterOutput, AppError) {
  use <- bool.guard(
    input.name == "" || input.email == "" || input.password == "",
    Error(errors.missing_registration_fields()),
  )
  let confirmation_token = tokens.new_secure_token()
  let now = timestamp.system_time()

  use registration <- result.try(
    deps.in_tx(fn(stores) {
      let registered =
        stores.accounts.register(RegisterAccountInput(
          name: input.name,
          email: input.email,
          password: input.password,
        ))
      case registered {
        Error(err) ->
          case deps.require_email_verification && err.code == error.Conflict {
            True -> Ok(AlreadyRegistered)
            False -> Error(err)
          }
        Ok(account) -> {
          use issued <- result.try(case deps.require_email_verification {
            True -> Ok(None)
            False ->
              session_issuer.issue(
                deps.tokens,
                stores.refresh_tokens,
                account,
                input.client,
                None,
                now,
              )
              |> result.map(Some)
          })
          use _ <- result.map(
            stores.verifications.add_email_token(
              email_verification_token.create(
                account.id,
                account.email,
                confirmation_token,
                now,
              ),
            ),
          )
          Created(account:, tokens: issued)
        }
      }
    }),
  )

  case registration {
    AlreadyRegistered -> Ok(VerificationPending)
    Created(account:, tokens: issued) -> {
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
      case issued {
        Some(tokens) -> Ok(SessionOpened(SessionOutput(account:, tokens:)))
        None -> Ok(VerificationPending)
      }
    }
  }
}
