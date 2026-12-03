import gleam/bool
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/time/timestamp.{type Timestamp}
import modules/users/domain/errors
import shared/domain/error.{type AppError}

pub const source_local = "LOCAL"

const max_email_length = 254

const max_email_local_length = 64

const max_img_url_length = 500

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
    /// Bumped whenever every session of the user must end (password change,
    /// logout). Access tokens carry the version they were issued for.
    token_version: Int,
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

/// Validates the data and creates a user. The email is stored normalized
/// (trimmed, lowercase).
pub fn create(name: String, email: String) -> Result(User, AppError) {
  use <- bool.guard(
    string.trim(name) == "" || string.trim(email) == "",
    Error(errors.missing_name_or_email()),
  )
  use name <- result.try(validate_name(name))
  use email <- result.map(validate_email(email))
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
    token_version: 0,
    created_at: timestamp.system_time(),
    updated_at: None,
  ))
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
    ProfileChanges(name:, img_url:) -> {
      use name <- result.try(case name {
        None -> Ok(user.state.name)
        Some(name) ->
          case string.trim(name) {
            "" -> Error(errors.name_cannot_be_empty())
            _ -> validate_name(name)
          }
      })
      use img_url <- result.map(case img_url {
        None -> Ok(user.state.img_url)
        Some(url) -> validate_img_url(url) |> result.map(Some)
      })
      User(UserSnapshot(..user.state, name:, img_url:))
    }
  }
}

pub fn ensure_can_sign_in(user: User) -> Result(Nil, AppError) {
  case user.state.active {
    True -> Ok(Nil)
    False -> Error(errors.account_disabled())
  }
}

/// The password of a user being created.
pub fn set_password_hash(user: User, hash: String) -> User {
  User(UserSnapshot(..user.state, password_hash: Some(hash)))
}

/// Replaces the password of an existing user. Every session opened with the
/// old one ends.
pub fn change_password_hash(user: User, hash: String) -> User {
  set_password_hash(user, hash) |> revoke_sessions
}

/// Ends every session of the user: access tokens issued so far stop being
/// accepted.
pub fn revoke_sessions(user: User) -> User {
  User(UserSnapshot(..user.state, token_version: user.state.token_version + 1))
}

pub fn verify_email(user: User) -> User {
  User(UserSnapshot(..user.state, email_verified: True))
}

pub fn record_access(user: User, at: Timestamp) -> User {
  User(UserSnapshot(..user.state, last_access: Some(at)))
}

pub fn validate_password(plain: String) -> Result(Nil, AppError) {
  let length = string.length(plain)
  use <- bool.guard(
    length < errors.min_password_length,
    Error(errors.password_too_short()),
  )
  use <- bool.guard(
    length > errors.max_password_length,
    Error(errors.password_too_long()),
  )
  Ok(Nil)
}

/// How an email is stored and looked up: trimmed and lowercase.
pub fn normalize_email(raw: String) -> String {
  raw |> string.trim |> string.lowercase
}

/// Normalizes the address and accepts only plain `local@domain.tld` ones:
/// ASCII, one `@`, no spaces, control characters, commas or angle brackets.
/// What is refused here can never reach a mail header or an SMTP command.
pub fn validate_email(raw: String) -> Result(String, AppError) {
  let email = normalize_email(raw)
  let invalid = Error(errors.invalid_email())
  use <- bool.guard(string.byte_size(email) > max_email_length, invalid)
  case string.split(email, "@") {
    [local, domain] -> {
      let labels = string.split(domain, ".")
      let valid =
        local != ""
        && string.byte_size(local) <= max_email_local_length
        && all_chars(local, is_local_char)
        && !string.starts_with(local, ".")
        && !string.ends_with(local, ".")
        && !string.contains(local, "..")
        && list.length(labels) >= 2
        && list.all(labels, fn(label) {
          label != ""
          && all_chars(label, is_domain_char)
          && !string.starts_with(label, "-")
          && !string.ends_with(label, "-")
        })
      case valid {
        True -> Ok(email)
        False -> invalid
      }
    }
    _ -> invalid
  }
}

fn validate_name(raw: String) -> Result(String, AppError) {
  let name = string.trim(raw)
  let valid =
    string.length(name) <= errors.max_name_length
    && all_chars(name, fn(char) { !is_control(char) })
  case valid {
    True -> Ok(name)
    False -> Error(errors.invalid_name())
  }
}

/// A profile picture is an absolute https URL: no other scheme can end up in
/// an `<img src>` of whoever renders the profile.
fn validate_img_url(raw: String) -> Result(String, AppError) {
  let url = string.trim(raw)
  let valid = case url {
    "https://" <> rest ->
      rest != ""
      && !string.starts_with(rest, "/")
      && string.byte_size(url) <= max_img_url_length
      && all_chars(url, is_url_char)
    _ -> False
  }
  case valid {
    True -> Ok(url)
    False -> Error(errors.invalid_img_url())
  }
}

fn all_chars(value: String, allowed: fn(Int) -> Bool) -> Bool {
  string.to_utf_codepoints(value)
  |> list.all(fn(codepoint) { allowed(string.utf_codepoint_to_int(codepoint)) })
}

fn is_control(char: Int) -> Bool {
  char < 32 || char == 127
}

fn is_alphanumeric(char: Int) -> Bool {
  { char >= 97 && char <= 122 } || { char >= 48 && char <= 57 }
}

// a-z 0-9 and the punctuation RFC 5322 allows in a dot-atom.
fn is_local_char(char: Int) -> Bool {
  is_alphanumeric(char)
  || list.contains(
    [
      33,
      35,
      36,
      37,
      38,
      39,
      42,
      43,
      45,
      46,
      47,
      61,
      63,
      94,
      95,
      96,
      123,
      124,
      125,
      126,
    ],
    char,
  )
}

fn is_domain_char(char: Int) -> Bool {
  is_alphanumeric(char) || char == 45
}

// Printable ASCII without space, quotes, angle brackets and backslash.
fn is_url_char(char: Int) -> Bool {
  char > 32 && char < 127 && !list.contains([34, 39, 60, 62, 92, 96], char)
}
