import modules/auth/domain/email_verification_token.{type EmailVerificationToken}
import modules/auth/domain/password_reset_token.{type PasswordResetToken}
import shared/domain/error.{type AppError}

pub type VerificationTokenRepository {
  VerificationTokenRepository(
    add_email_token: fn(EmailVerificationToken) -> Result(Nil, AppError),
    lock_email_token: fn(String) -> Result(EmailVerificationToken, AppError),
    save_email_token: fn(EmailVerificationToken) -> Result(Nil, AppError),
    add_password_reset_token: fn(PasswordResetToken) -> Result(Nil, AppError),
    lock_password_reset_token: fn(String) ->
      Result(PasswordResetToken, AppError),
    save_password_reset_token: fn(PasswordResetToken) -> Result(Nil, AppError),
  )
}
