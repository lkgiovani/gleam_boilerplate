import gleam/int
import shared/domain/error.{type AppError}

pub const min_password_length = 8

pub fn missing_name_or_email() -> AppError {
  error.invalid_argument("Name and email are required")
}

pub fn name_cannot_be_empty() -> AppError {
  error.invalid_argument("Name cannot be empty")
}

pub fn no_fields_to_update() -> AppError {
  error.invalid_argument("No fields to update")
}

pub fn missing_registration_fields() -> AppError {
  error.invalid_argument("Name, email and password are required")
}

pub fn password_too_short() -> AppError {
  error.invalid_argument(
    "Password must be at least "
    <> int.to_string(min_password_length)
    <> " characters",
  )
}

pub fn new_password_too_short() -> AppError {
  error.invalid_argument(
    "New password must be at least "
    <> int.to_string(min_password_length)
    <> " characters",
  )
}

pub fn email_taken(email: String) -> AppError {
  error.conflict("email " <> email <> " already in use")
}

pub fn user_not_found() -> AppError {
  error.not_found("User not found")
}

pub fn invalid_credentials() -> AppError {
  error.unauthenticated("invalid credentials")
}

pub fn account_disabled() -> AppError {
  error.unauthenticated("account disabled")
}

pub fn current_password_incorrect() -> AppError {
  error.unauthenticated("Current password is incorrect")
}

pub fn no_local_password() -> AppError {
  error.failed_precondition("User has no local password")
}

pub fn failed_to_hash_password(cause: String) -> AppError {
  error.internal("failed to hash password") |> error.with_cause(cause)
}
