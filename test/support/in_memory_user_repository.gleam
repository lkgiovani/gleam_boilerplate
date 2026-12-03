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
    // Like the Postgres repository: only the fields that differ between
    // before and after are written over the stored row.
    save: fn(before, after) {
      case table.get(rows, key(after)) {
        Error(Nil) -> Error(errors.user_not_found())
        Ok(current) -> {
          let b = user.snapshot(before)
          let a = user.snapshot(after)
          let c = user.snapshot(current)
          let stored =
            user.restore(
              UserSnapshot(
                ..c,
                name: pick(b.name, a.name, c.name),
                email: pick(b.email, a.email, c.email),
                password_hash: pick(
                  b.password_hash,
                  a.password_hash,
                  c.password_hash,
                ),
                img_url: pick(b.img_url, a.img_url, c.img_url),
                admin: pick(b.admin, a.admin, c.admin),
                active: pick(b.active, a.active, c.active),
                email_verified: pick(
                  b.email_verified,
                  a.email_verified,
                  c.email_verified,
                ),
                source: pick(b.source, a.source, c.source),
                metadata: pick(b.metadata, a.metadata, c.metadata),
                last_access: pick(b.last_access, a.last_access, c.last_access),
                token_version: case a.token_version == b.token_version {
                  True -> c.token_version
                  False -> c.token_version + 1
                },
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

/// The new value when it changed, otherwise what is stored now.
fn pick(old: a, new: a, stored: a) -> a {
  case old == new {
    True -> stored
    False -> new
  }
}
