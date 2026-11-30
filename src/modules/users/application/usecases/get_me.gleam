import gleam/result
import modules/users/application/dto.{type GetMeInput, type ProfileOutput}
import modules/users/application/mappers
import modules/users/domain/user_repository.{type UserRepository}
import shared/domain/error.{type AppError}

pub fn execute(
  users: UserRepository,
  input: GetMeInput,
) -> Result(ProfileOutput, AppError) {
  users.get_by_id(input.user_id) |> result.map(mappers.to_account)
}
