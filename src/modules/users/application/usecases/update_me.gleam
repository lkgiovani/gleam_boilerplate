import gleam/result
import modules/users/application/dto.{type ProfileOutput, type UpdateMeInput}
import modules/users/application/mappers
import modules/users/domain/user.{ProfileChanges}
import modules/users/domain/user_repository.{type UserRepository}
import shared/domain/error.{type AppError}

pub fn execute(
  users: UserRepository,
  input: UpdateMeInput,
) -> Result(ProfileOutput, AppError) {
  use found <- result.try(users.get_by_id(input.user_id))
  use changed <- result.try(user.update_profile(
    found,
    ProfileChanges(name: input.name, img_url: input.img_url),
  ))
  users.save(found, changed) |> result.map(mappers.to_account)
}
