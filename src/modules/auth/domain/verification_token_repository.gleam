import gleam/time/timestamp.{type Timestamp}
import modules/auth/domain/email_verification_token.{type EmailVerificationToken}
import modules/auth/domain/password_reset_token.{type PasswordResetToken}
import shared/domain/error.{type AppError}

/// Stores the single-use tokens sent by email. They are looked up by the
/// SHA-256 of the token (`tokens.hash_token`): the token itself is not stored.
pub type VerificationTokenRepository {
  VerificationTokenRepository(
    add_email_token: fn(EmailVerificationToken) -> Result(Nil, AppError),
    lock_email_token: fn(String) -> Result(EmailVerificationToken, AppError),
    save_email_token: fn(EmailVerificationToken) -> Result(Nil, AppError),
    /// Makes every pending email token of the user (user id) unusable.
    invalidate_email_tokens: fn(Int, Timestamp) -> Result(Nil, AppError),
    add_password_reset_token: fn(PasswordResetToken) -> Result(Nil, AppError),
    lock_password_reset_token: fn(String) ->
      Result(PasswordResetToken, AppError),
    save_password_reset_token: fn(PasswordResetToken) -> Result(Nil, AppError),
    /// Makes every pending reset token of the user (user id) unusable.
    invalidate_password_reset_tokens: fn(Int, Timestamp) ->
      Result(Nil, AppError),
    /// Deletes the tokens that expired before the instant. Returns how many.
    purge_expired: fn(Timestamp) -> Result(Int, AppError),
  )
}
