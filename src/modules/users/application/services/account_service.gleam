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
      users.get_by_email(email) |> result.map(mappers.to_account)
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
  )
}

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
  use _ <- result.try(ensure_email_available(users, input.email))
  use hash <- result.try(hash_password(hasher, input.password))
  use new_user <- result.try(user.create_local(input.name, input.email, hash))
  users.add(new_user) |> result.map(mappers.to_account)
}

fn authenticate(
  users: UserRepository,
  hasher: PasswordHasher,
  email: String,
  password: String,
) -> Result(Account, AppError) {
  use found <- result.try(
    users.get_by_email(email)
    |> result.map_error(fn(err) {
      case error.is_not_found(err) {
        True -> errors.invalid_credentials()
        False -> err
      }
    }),
  )
  use _ <- result.try(user.ensure_can_sign_in(found))

  case user.password_hash(found) {
    Some(hash) ->
      case hasher.matches(hash, password) {
        True -> Ok(mappers.to_account(found))
        False -> Error(errors.invalid_credentials())
      }
    None -> Error(errors.invalid_credentials())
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
  use found <- change(users, id)
  case user.password_hash(found) {
    None -> Error(errors.no_local_password())
    Some(hash) ->
      case hasher.matches(hash, current) {
        False -> Error(errors.current_password_incorrect())
        True ->
          hash_password(hasher, next)
          |> result.map(user.set_password_hash(found, _))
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
  hash_password(hasher, next) |> result.map(user.set_password_hash(found, _))
}

fn change(
  users: UserRepository,
  id: Int,
  apply: fn(User) -> Result(User, AppError),
) -> Result(Nil, AppError) {
  use found <- result.try(users.get_by_id(id))
  use changed <- result.try(apply(found))
  users.save(changed) |> result.replace(Nil)
}

fn hash_password(
  hasher: PasswordHasher,
  plain: String,
) -> Result(String, AppError) {
  hasher.hash(plain) |> result.map_error(errors.failed_to_hash_password)
}
