import gleam/int
import gleam/result
import modules/security/application/dto.{type UnblockUserInput}
import modules/security/domain/security_repository.{type SecurityRepository}
import shared/domain/error.{type AppError}

pub type Deps {
  Deps(repository: SecurityRepository, log_warning: fn(String) -> Nil)
}

pub fn execute(deps: Deps, input: UnblockUserInput) -> Result(Nil, AppError) {
  use _ <- result.map(deps.repository.unblock_user(
    input.user_id,
    input.unblocked_by,
  ))
  deps.log_warning(
    "user unblocked user_id="
    <> int.to_string(input.user_id)
    <> " unblocked_by="
    <> int.to_string(input.unblocked_by),
  )
}
