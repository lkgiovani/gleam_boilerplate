import modules/users/domain/user.{type User}
import shared/domain/error.{type AppError}

pub type UserRepository {
  UserRepository(
    add: fn(User) -> Result(User, AppError),
    /// Persists what changed between the user as it was loaded and the user as
    /// it is now (before, after). Only the changed fields are written, so two
    /// concurrent changes to different fields never undo each other.
    save: fn(User, User) -> Result(User, AppError),
    get_by_id: fn(Int) -> Result(User, AppError),
    /// Takes the normalized email (`user.normalize_email`).
    get_by_email: fn(String) -> Result(User, AppError),
  )
}
