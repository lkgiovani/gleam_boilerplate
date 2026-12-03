import gleam/bool
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import gleam/time/timestamp.{type Timestamp}
import modules/users/application/mappers
import modules/users/application/services/ensure_email_available.{
  ensure_email_available,
}
import modules/users/contract/accounts.{
  type Account, type Accounts, type RegisterAccountInput, Accounts,
}
import modules/users/domain/errors
import modules/users/domain/password_hasher.{type PasswordHasher}
import modules/users/domain/user.{type User}
import modules/users/domain/user_repository.{type UserRepository}
import shared/domain/error.{type AppError}

pub fn new(users: UserRepository, hasher: PasswordHasher) -> Accounts {
  Accounts(
    register: register(users, hasher, _),
    authenticate: fn(email, password) {
      authenticate(users, hasher, email, password)
    },
    get: fn(id) { users.get_by_id(id) |> result.map(mappers.to_account) },
    get_by_email: fn(email) {
      users.get_by_email(user.normalize_email(email))
      |> result.map(mappers.to_account)
    },
    confirm_email: fn(id) {
      change(users, id, fn(u) { Ok(user.verify_email(u)) })
    },
    change_password: fn(id, current, next) {
      change_password(users, hasher, id, current, next)
    },
    reset_password: fn(id, next) { reset_password(users, hasher, id, next) },
    record_access: fn(id, at: Timestamp) {
      change(users, id, fn(u) { Ok(user.record_access(u, at)) })
    },
    revoke_sessions: fn(id) {
      change(users, id, fn(u) { Ok(user.revoke_sessions(u)) })
    },
  )
}

/// The password is hashed before the email is looked up, so a taken email and
/// a free one cost the same work.
fn register(
  users: UserRepository,
  hasher: PasswordHasher,
  input: RegisterAccountInput,
) -> Result(Account, AppError) {
  use <- bool.guard(
    input.name == "" || input.email == "" || input.password == "",
    Error(errors.missing_registration_fields()),
  )
  use _ <- result.try(user.validate_password(input.password))
  use _ <- result.try(user.create(input.name, input.email))
  use hash <- result.try(hash_password(hasher, input.password))
  use new_user <- result.try(user.create_local(input.name, input.email, hash))
  use _ <- result.try(ensure_email_available(users, user.email(new_user)))
  users.add(new_user) |> result.map(mappers.to_account)
}

/// Unknown email, account without a local password and wrong password all end
/// in the same error after one password derivation, so neither the answer nor
/// its timing tells whether the account exists. The account state is checked
/// only after the password matched.
fn authenticate(
  users: UserRepository,
  hasher: PasswordHasher,
  email: String,
  password: String,
) -> Result(Account, AppError) {
  use <- bool.guard(
    string.length(password) > errors.max_password_length,
    Error(errors.invalid_credentials()),
  )
  let rejected = fn() {
    let _ = hasher.hash(password)
    Error(errors.invalid_credentials())
  }
  case users.get_by_email(user.normalize_email(email)) {
    Error(err) ->
      case error.is_not_found(err) {
        True -> rejected()
        False -> Error(err)
      }
    Ok(found) ->
      case user.password_hash(found) {
        None -> rejected()
        Some(hash) ->
          case hasher.matches(hash, password) {
            False -> Error(errors.invalid_credentials())
            True -> {
              use _ <- result.map(user.ensure_can_sign_in(found))
              mappers.to_account(found)
            }
          }
      }
  }
}

fn change_password(
  users: UserRepository,
  hasher: PasswordHasher,
  id: Int,
  current: String,
  next: String,
) -> Result(Nil, AppError) {
  use <- bool.guard(
    string.length(next) < errors.min_password_length,
    Error(errors.new_password_too_short()),
  )
  use _ <- result.try(user.validate_password(next))
  use <- bool.guard(
    string.length(current) > errors.max_password_length,
    Error(errors.current_password_incorrect()),
  )
  use found <- change(users, id)
  case user.password_hash(found) {
    None -> Error(errors.no_local_password())
    Some(hash) ->
      case hasher.matches(hash, current) {
        False -> Error(errors.current_password_incorrect())
        True ->
          hash_password(hasher, next)
          |> result.map(user.change_password_hash(found, _))
      }
  }
}

fn reset_password(
  users: UserRepository,
  hasher: PasswordHasher,
  id: Int,
  next: String,
) -> Result(Nil, AppError) {
  use _ <- result.try(user.validate_password(next))
  use found <- change(users, id)
  hash_password(hasher, next)
  |> result.map(user.change_password_hash(found, _))
}

fn change(
  users: UserRepository,
  id: Int,
  apply: fn(User) -> Result(User, AppError),
) -> Result(Nil, AppError) {
  use found <- result.try(users.get_by_id(id))
  use changed <- result.try(apply(found))
  users.save(found, changed) |> result.replace(Nil)
}

fn hash_password(
  hasher: PasswordHasher,
  plain: String,
) -> Result(String, AppError) {
  hasher.hash(plain) |> result.map_error(errors.failed_to_hash_password)
}
