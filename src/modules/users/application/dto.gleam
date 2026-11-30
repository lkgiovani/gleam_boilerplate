import gleam/option.{type Option}
import modules/users/contract/accounts.{type Account}

pub type UserOutput {
  UserOutput(id: Int, name: String, email: String)
}

pub type ProfileOutput =
  Account

pub type CreateUserInput {
  CreateUserInput(name: String, email: String)
}

pub type GetUserInput {
  GetUserInput(id: Int)
}

pub type GetMeInput {
  GetMeInput(user_id: Int)
}

pub type UpdateMeInput {
  UpdateMeInput(user_id: Int, name: Option(String), img_url: Option(String))
}
