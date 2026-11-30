import shared/domain/error.{type AppError}

pub fn no_active_block() -> AppError {
  error.not_found("No active block found for user")
}
