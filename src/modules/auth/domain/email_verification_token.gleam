import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/time/timestamp.{type Timestamp}
import modules/auth/domain/single_use
import modules/auth/domain/tokens
import shared/domain/error.{type AppError}

pub type EmailVerificationSnapshot {
  EmailVerificationSnapshot(
    id: Int,
    user_id: Int,
    email: String,
    /// SHA-256 of the token sent by email: the token itself is never stored.
    token_hash: String,
    expires_at: Timestamp,
    verified_at: Option(Timestamp),
    used: Bool,
    created_at: Timestamp,
  )
}

pub opaque type EmailVerificationToken {
  EmailVerificationToken(state: EmailVerificationSnapshot)
}

/// `raw_token` is the secret sent by email; only its hash is kept.
pub fn create(
  user_id: Int,
  email: String,
  raw_token: String,
  now: Timestamp,
) -> EmailVerificationToken {
  EmailVerificationToken(EmailVerificationSnapshot(
    id: 0,
    user_id:,
    email:,
    token_hash: tokens.hash_token(raw_token),
    expires_at: timestamp.add(now, single_use.email_verification_ttl()),
    verified_at: None,
    used: False,
    created_at: now,
  ))
}

pub fn restore(snapshot: EmailVerificationSnapshot) -> EmailVerificationToken {
  EmailVerificationToken(snapshot)
}

pub fn snapshot(token: EmailVerificationToken) -> EmailVerificationSnapshot {
  token.state
}

pub fn user_id(token: EmailVerificationToken) -> Int {
  token.state.user_id
}

pub fn consume(
  token: EmailVerificationToken,
  now: Timestamp,
) -> Result(EmailVerificationToken, AppError) {
  use _ <- result.map(single_use.ensure_usable(
    token.state.used,
    token.state.expires_at,
    now,
  ))
  EmailVerificationToken(
    EmailVerificationSnapshot(..token.state, used: True, verified_at: Some(now)),
  )
}
