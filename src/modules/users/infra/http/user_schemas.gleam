import gleam/dynamic/decode.{type Decoder}
import gleam/option.{type Option, None, Some}

pub type CreateUserBody {
  CreateUserBody(name: String, email: String)
}

pub fn create_user_body() -> Decoder(CreateUserBody) {
  use name <- decode.optional_field("name", "", decode.string)
  use email <- decode.optional_field("email", "", decode.string)
  decode.success(CreateUserBody(name:, email:))
}

pub type UpdateMeBody {
  UpdateMeBody(name: Option(String), img_url: Option(String))
}

pub fn update_me_body() -> Decoder(UpdateMeBody) {
  use name <- decode.optional_field("name", None, some(decode.string))
  use img_url <- decode.optional_field("img_url", None, some(decode.string))
  decode.success(UpdateMeBody(name:, img_url:))
}

fn some(decoder: Decoder(a)) -> Decoder(Option(a)) {
  decode.map(decoder, Some)
}
