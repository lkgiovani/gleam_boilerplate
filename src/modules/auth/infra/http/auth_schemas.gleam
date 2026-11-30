import gleam/dynamic/decode.{type Decoder}

fn field(name: String, next: fn(String) -> Decoder(a)) -> Decoder(a) {
  decode.optional_field(name, "", decode.string, next)
}

pub type RegisterBody {
  RegisterBody(name: String, email: String, password: String, device_id: String)
}

pub fn register_body() -> Decoder(RegisterBody) {
  use name <- field("name")
  use email <- field("email")
  use password <- field("password")
  use device_id <- field("device_id")
  decode.success(RegisterBody(name:, email:, password:, device_id:))
}

pub type LoginBody {
  LoginBody(email: String, password: String, device_id: String)
}

pub fn login_body() -> Decoder(LoginBody) {
  use email <- field("email")
  use password <- field("password")
  use device_id <- field("device_id")
  decode.success(LoginBody(email:, password:, device_id:))
}

pub type RefreshBody {
  RefreshBody(refresh_token: String, device_id: String)
}

pub const empty_refresh_body = RefreshBody(refresh_token: "", device_id: "")

pub fn refresh_body() -> Decoder(RefreshBody) {
  use refresh_token <- field("refresh_token")
  use device_id <- field("device_id")
  decode.success(RefreshBody(refresh_token:, device_id:))
}

pub fn token_body() -> Decoder(String) {
  use token <- field("token")
  decode.success(token)
}

pub fn forgot_password_body() -> Decoder(String) {
  use email <- field("email")
  decode.success(email)
}

pub type ResetPasswordBody {
  ResetPasswordBody(token: String, new_password: String)
}

pub fn reset_password_body() -> Decoder(ResetPasswordBody) {
  use token <- field("token")
  use new_password <- field("new_password")
  decode.success(ResetPasswordBody(token:, new_password:))
}

pub type ChangePasswordBody {
  ChangePasswordBody(current_password: String, new_password: String)
}

pub fn change_password_body() -> Decoder(ChangePasswordBody) {
  use current_password <- field("current_password")
  use new_password <- field("new_password")
  decode.success(ChangePasswordBody(current_password:, new_password:))
}
