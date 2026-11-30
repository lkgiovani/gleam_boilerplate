import gleam/order
import gleam/time/duration
import gleam/time/timestamp.{type Timestamp}
import modules/auth/domain/errors
import shared/domain/error.{type AppError}

pub fn email_verification_ttl() -> duration.Duration {
  duration.hours(24)
}

pub fn password_reset_ttl() -> duration.Duration {
  duration.hours(1)
}

pub fn ensure_usable(
  used: Bool,
  expires_at: Timestamp,
  now: Timestamp,
) -> Result(Nil, AppError) {
  case used, timestamp.compare(now, expires_at) {
    True, _ -> Error(errors.token_already_used())
    False, order.Gt -> Error(errors.token_expired())
    False, _ -> Ok(Nil)
  }
}
