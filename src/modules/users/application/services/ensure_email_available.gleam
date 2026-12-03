import modules/users/domain/errors
import modules/users/domain/user_repository.{type UserRepository}
import shared/domain/error.{type AppError}

/// `email` is the normalized address.
pub fn ensure_email_available(
  users: UserRepository,
  email: String,
) -> Result(Nil, AppError) {
  case users.get_by_email(email) {
    Ok(_) -> Error(errors.email_taken())
    Error(err) ->
      case error.is_not_found(err) {
        True -> Ok(Nil)
        False -> Error(err)
      }
  }
}
