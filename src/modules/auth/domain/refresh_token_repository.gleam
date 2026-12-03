import gleam/time/timestamp.{type Timestamp}
import modules/auth/domain/refresh_token.{type RefreshToken}
import shared/domain/error.{type AppError}

pub type RefreshTokenRepository {
  RefreshTokenRepository(
    add: fn(RefreshToken) -> Result(Nil, AppError),
    save: fn(RefreshToken) -> Result(Nil, AppError),
    lock_by_token_hash: fn(String) -> Result(RefreshToken, AppError),
    revoke_family: fn(String, Timestamp) -> Result(Nil, AppError),
    revoke_all_for_user: fn(Int, Timestamp) -> Result(Nil, AppError),
    /// Deletes the tokens that expired before the instant. Returns how many.
    purge_expired: fn(Timestamp) -> Result(Int, AppError),
  )
}
