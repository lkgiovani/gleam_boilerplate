import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/result
import gleam/time/timestamp
import modules/users/domain/errors
import modules/users/domain/user.{type User, UserSnapshot}
import modules/users/domain/user_repository.{type UserRepository, UserRepository}
import shared/domain/error.{type AppError}
import support/table.{type Table}

pub fn new(rows: Table(User)) -> UserRepository {
  UserRepository(
    add: fn(new_user) {
      case find_by_email(rows, user.email(new_user)) {
        Ok(_) -> Error(error.conflict("User already exists"))
        Error(_) -> {
          let s = user.snapshot(new_user)
          let stored =
            user.restore(
              UserSnapshot(
                ..s,
                id: table.next_id(rows),
                updated_at: Some(s.created_at),
              ),
            )
          table.put(rows, key(stored), stored)
          Ok(stored)
        }
      }
    },
    save: fn(changed) {
      case table.get(rows, key(changed)) {
        Error(Nil) -> Error(errors.user_not_found())
        Ok(_) -> {
          let stored =
            user.restore(
              UserSnapshot(
                ..user.snapshot(changed),
                updated_at: Some(timestamp.system_time()),
              ),
            )
          table.put(rows, key(stored), stored)
          Ok(stored)
        }
      }
    },
    get_by_id: fn(id) {
      table.get(rows, int.to_string(id))
      |> result.replace_error(errors.user_not_found())
    },
    get_by_email: find_by_email(rows, _),
  )
}

fn key(u: User) -> String {
  int.to_string(user.id(u))
}

fn find_by_email(rows: Table(User), email: String) -> Result(User, AppError) {
  table.values(rows)
  |> list.find(fn(u) { user.email(u) == email })
  |> result.replace_error(errors.user_not_found())
}
