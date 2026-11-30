import gleam/result
import modules/users/application/dto.{type GetUserInput, type UserOutput}
import modules/users/application/mappers
import modules/users/domain/user_repository.{type UserRepository}
import shared/domain/error.{type AppError}

pub fn execute(
  users: UserRepository,
  input: GetUserInput,
) -> Result(UserOutput, AppError) {
  users.get_by_id(input.id) |> result.map(mappers.to_user_output)
}
