import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/time/timestamp.{type Timestamp}
import modules/auth/domain/single_use
import shared/domain/error.{type AppError}

pub type PasswordResetSnapshot {
  PasswordResetSnapshot(
    id: Int,
    user_id: Int,
    email: String,
    token: String,
    expires_at: Timestamp,
    used: Bool,
    used_at: Option(Timestamp),
    created_at: Timestamp,
  )
}

pub opaque type PasswordResetToken {
  PasswordResetToken(state: PasswordResetSnapshot)
}

pub fn create(
  user_id: Int,
  email: String,
  token: String,
  now: Timestamp,
) -> PasswordResetToken {
  PasswordResetToken(PasswordResetSnapshot(
    id: 0,
    user_id:,
    email:,
    token:,
    expires_at: timestamp.add(now, single_use.password_reset_ttl()),
    used: False,
    used_at: None,
    created_at: now,
  ))
}

pub fn restore(snapshot: PasswordResetSnapshot) -> PasswordResetToken {
  PasswordResetToken(snapshot)
}

pub fn snapshot(token: PasswordResetToken) -> PasswordResetSnapshot {
  token.state
}

pub fn user_id(token: PasswordResetToken) -> Int {
  token.state.user_id
}

pub fn consume(
  token: PasswordResetToken,
  now: Timestamp,
) -> Result(PasswordResetToken, AppError) {
  use _ <- result.map(single_use.ensure_usable(
    token.state.used,
    token.state.expires_at,
    now,
  ))
  PasswordResetToken(
    PasswordResetSnapshot(..token.state, used: True, used_at: Some(now)),
  )
}
