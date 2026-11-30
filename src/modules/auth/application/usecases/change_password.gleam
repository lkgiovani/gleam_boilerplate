import gleam/bool
import modules/auth/application/dto.{type ChangePasswordInput}
import modules/auth/domain/errors
import modules/users/contract/accounts.{type Accounts}
import shared/domain/error.{type AppError}

pub fn execute(
  accounts: Accounts,
  input: ChangePasswordInput,
) -> Result(Nil, AppError) {
  use <- bool.guard(
    input.current_password == "" || input.new_password == "",
    Error(errors.missing_password_fields()),
  )
  accounts.change_password(
    input.user_id,
    input.current_password,
    input.new_password,
  )
}
