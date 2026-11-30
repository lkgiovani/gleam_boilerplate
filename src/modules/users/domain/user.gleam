import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/time/timestamp.{type Timestamp}
import modules/users/domain/errors
import shared/domain/error.{type AppError}

pub const source_local = "LOCAL"

pub type UserSnapshot {
  UserSnapshot(
    id: Int,
    name: String,
    email: String,
    password_hash: Option(String),
    img_url: Option(String),
    admin: Bool,
    active: Bool,
    email_verified: Bool,
    source: String,
    metadata: Option(String),
    last_access: Option(Timestamp),
    created_at: Timestamp,
    updated_at: Option(Timestamp),
  )
}

pub opaque type User {
  User(state: UserSnapshot)
}

pub type ProfileChanges {
  ProfileChanges(name: Option(String), img_url: Option(String))
}

pub fn create(name: String, email: String) -> Result(User, AppError) {
  case name, email {
    "", _ | _, "" -> Error(errors.missing_name_or_email())
    _, _ ->
      Ok(
        User(UserSnapshot(
          id: 0,
          name:,
          email:,
          password_hash: None,
          img_url: None,
          admin: False,
          active: True,
          email_verified: False,
          source: source_local,
          metadata: None,
          last_access: None,
          created_at: timestamp.system_time(),
          updated_at: None,
        )),
      )
  }
}

pub fn create_local(
  name: String,
  email: String,
  password_hash: String,
) -> Result(User, AppError) {
  create(name, email) |> result.map(set_password_hash(_, password_hash))
}

pub fn restore(snapshot: UserSnapshot) -> User {
  User(snapshot)
}

pub fn snapshot(user: User) -> UserSnapshot {
  user.state
}

pub fn id(user: User) -> Int {
  user.state.id
}

pub fn name(user: User) -> String {
  user.state.name
}

pub fn email(user: User) -> String {
  user.state.email
}

pub fn password_hash(user: User) -> Option(String) {
  user.state.password_hash
}

pub fn update_profile(
  user: User,
  changes: ProfileChanges,
) -> Result(User, AppError) {
  case changes {
    ProfileChanges(name: None, img_url: None) ->
      Error(errors.no_fields_to_update())
    ProfileChanges(name: Some(""), ..) -> Error(errors.name_cannot_be_empty())
    ProfileChanges(name:, img_url:) ->
      Ok(User(
        UserSnapshot(
          ..user.state,
          name: option.unwrap(name, user.state.name),
          img_url: option.or(img_url, user.state.img_url),
        ),
      ))
  }
}

pub fn ensure_can_sign_in(user: User) -> Result(Nil, AppError) {
  case user.state.active {
    True -> Ok(Nil)
    False -> Error(errors.account_disabled())
  }
}

pub fn set_password_hash(user: User, hash: String) -> User {
  User(UserSnapshot(..user.state, password_hash: Some(hash)))
}

pub fn verify_email(user: User) -> User {
  User(UserSnapshot(..user.state, email_verified: True))
}

pub fn record_access(user: User, at: Timestamp) -> User {
  User(UserSnapshot(..user.state, last_access: Some(at)))
}

pub fn validate_password(plain: String) -> Result(Nil, AppError) {
  case string.length(plain) < errors.min_password_length {
    True -> Error(errors.password_too_short())
    False -> Ok(Nil)
  }
}
