import modules/users/domain/user.{type User}
import shared/domain/error.{type AppError}

pub type UserRepository {
  UserRepository(
    add: fn(User) -> Result(User, AppError),
    save: fn(User) -> Result(User, AppError),
    get_by_id: fn(Int) -> Result(User, AppError),
    get_by_email: fn(String) -> Result(User, AppError),
  )
}
