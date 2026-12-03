import shared/domain/error.{type AppError}

pub fn missing_credentials() -> AppError {
  error.invalid_argument("Email and password are required")
}

pub fn missing_registration_fields() -> AppError {
  error.invalid_argument("Name, email and password are required")
}

pub fn missing_refresh_token() -> AppError {
  error.invalid_argument("Refresh token is required")
}

pub fn missing_logout_fields() -> AppError {
  error.invalid_argument("User ID and token ID are required")
}

pub fn missing_password_fields() -> AppError {
  error.invalid_argument("Current and new password are required")
}

pub fn missing_reset_fields() -> AppError {
  error.invalid_argument("Token and new password are required")
}

pub fn missing_token() -> AppError {
  error.invalid_argument("Token is required")
}

pub fn missing_forgot_email() -> AppError {
  error.invalid_argument("Email is required")
}

pub fn invalid_refresh_token() -> AppError {
  error.unauthenticated("invalid refresh token")
}

pub fn refresh_token_not_found() -> AppError {
  error.unauthenticated("refresh token not found")
}

pub fn refresh_token_revoked() -> AppError {
  error.unauthenticated("refresh token has been revoked")
}

pub fn token_reuse_detected() -> AppError {
  error.unauthenticated("token reuse detected")
}

pub fn user_not_found_for_auth() -> AppError {
  error.unauthenticated("user not found")
}

pub fn missing_auth_token() -> AppError {
  error.unauthenticated("missing authentication token")
}

pub fn invalid_or_expired_auth_token() -> AppError {
  error.unauthenticated("invalid or expired token")
}

pub fn token_revoked() -> AppError {
  error.unauthenticated("token has been revoked")
}

pub fn account_disabled() -> AppError {
  error.unauthenticated("account disabled")
}

pub fn email_not_verified() -> AppError {
  error.permission_denied("email not verified")
}

pub fn account_blocked(reason: String) -> AppError {
  case reason {
    "" -> error.permission_denied("account blocked")
    _ -> error.permission_denied("account blocked: " <> reason)
  }
}

pub fn invalid_or_expired_verification_token() -> AppError {
  error.not_found("Invalid or expired token")
}

pub fn token_already_used() -> AppError {
  error.conflict("Token already used")
}

pub fn token_expired() -> AppError {
  error.expired("Token has expired")
}

pub fn failed_to_rotate_token(cause: AppError) -> AppError {
  error.internal("failed to rotate token") |> error.with_cause(cause.message)
}

pub fn failed_to_blacklist_token(cause: String) -> AppError {
  error.internal("failed to blacklist access token") |> error.with_cause(cause)
}

pub fn failed_to_check_blacklist(cause: String) -> AppError {
  error.internal("failed to check token blacklist") |> error.with_cause(cause)
}

pub fn failed_to_send_reset_email(cause: String) -> AppError {
  error.internal("failed to send reset email") |> error.with_cause(cause)
}

pub fn refresh_token_storage_not_found() -> AppError {
  error.not_found("Refresh token not found")
}

pub fn email_verification_token_not_found() -> AppError {
  error.not_found("Email verification token not found")
}

pub fn password_reset_token_not_found() -> AppError {
  error.not_found("Password reset token not found")
}
