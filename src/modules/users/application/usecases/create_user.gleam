import gleam/result
import modules/users/application/dto.{type CreateUserInput, type UserOutput}
import modules/users/application/mappers
import modules/users/application/services/ensure_email_available.{
  ensure_email_available,
}
import modules/users/domain/user
import modules/users/domain/user_repository.{type UserRepository}
import shared/domain/error.{type AppError}

pub fn execute(
  users: UserRepository,
  input: CreateUserInput,
) -> Result(UserOutput, AppError) {
  use new_user <- result.try(user.create(input.name, input.email))
  use _ <- result.try(ensure_email_available(users, user.email(new_user)))
  users.add(new_user) |> result.map(mappers.to_user_output)
}
