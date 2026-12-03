import gleam/dynamic/decode.{type Decoder}
import gleam/int
import gleam/list
import gleam/option.{type Option}
import gleam/string
import gleam/time/timestamp.{type Timestamp}
import modules/users/domain/errors
import modules/users/domain/user.{type User, UserSnapshot}
import modules/users/domain/user_repository.{type UserRepository, UserRepository}
import pog
import shared/domain/error.{type AppError}
import shared/infra/persistence/postgres

const entity = "User"

const columns =
  "id, name, email, password, img_url, admin, active, email_verified, source, metadata::text, last_access, token_version, created_at, updated_at"

pub fn new(db: pog.Connection) -> UserRepository {
  UserRepository(
    add: add(db, _),
    save: fn(before, after) { save(db, before, after) },
    get_by_id: get_by_id(db, _),
    get_by_email: get_by_email(db, _),
  )
}

fn add(db: pog.Connection, new_user: User) -> Result(User, AppError) {
  let s = user.snapshot(new_user)
  let sql = "
    INSERT INTO users (name, email, password, img_url, admin, active, email_verified,
                       source, metadata, last_access, created_at, updated_at)
    VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9::text::jsonb, $10, $11, $11)
    RETURNING " <> columns

  pog.query(sql)
  |> pog.parameter(pog.text(s.name))
  |> pog.parameter(pog.text(s.email))
  |> pog.parameter(pog.nullable(pog.text, s.password_hash))
  |> pog.parameter(pog.nullable(pog.text, s.img_url))
  |> pog.parameter(pog.bool(s.admin))
  |> pog.parameter(pog.bool(s.active))
  |> pog.parameter(pog.bool(s.email_verified))
  |> pog.parameter(pog.text(s.source))
  |> pog.parameter(pog.nullable(pog.text, s.metadata))
  |> pog.parameter(pog.nullable(pog.timestamp, s.last_access))
  |> pog.parameter(pog.timestamp(s.created_at))
  |> pog.returning(row_decoder())
  |> pog.execute(db)
  |> postgres.single(entity:, not_found: errors.user_not_found())
}

/// A column to write: its name, the cast of its parameter and the value.
type Change {
  Change(column: String, cast: String, value: pog.Value)
}

/// Writes only the columns that differ between `before` and `after`, so a
/// request working on a stale copy never puts old values back (a profile
/// update cannot undo a concurrent password change). `token_version` is
/// incremented in the database for the same reason.
fn save(
  db: pog.Connection,
  before: User,
  after: User,
) -> Result(User, AppError) {
  let b = user.snapshot(before)
  let a = user.snapshot(after)
  let changes =
    [
      #(b.name != a.name, Change("name", "", pog.text(a.name))),
      #(b.email != a.email, Change("email", "", pog.text(a.email))),
      #(
        b.password_hash != a.password_hash,
        Change("password", "", pog.nullable(pog.text, a.password_hash)),
      ),
      #(
        b.img_url != a.img_url,
        Change("img_url", "", pog.nullable(pog.text, a.img_url)),
      ),
      #(b.admin != a.admin, Change("admin", "", pog.bool(a.admin))),
      #(b.active != a.active, Change("active", "", pog.bool(a.active))),
      #(
        b.email_verified != a.email_verified,
        Change("email_verified", "", pog.bool(a.email_verified)),
      ),
      #(b.source != a.source, Change("source", "", pog.text(a.source))),
      #(
        b.metadata != a.metadata,
        Change("metadata", "::text::jsonb", pog.nullable(pog.text, a.metadata)),
      ),
      #(
        b.last_access != a.last_access,
        Change("last_access", "", pog.nullable(pog.timestamp, a.last_access)),
      ),
    ]
    |> list.filter_map(fn(entry) {
      case entry.0 {
        True -> Ok(entry.1)
        False -> Error(Nil)
      }
    })
    |> list.append([
      Change("updated_at", "", pog.timestamp(timestamp.system_time())),
    ])

  // $1 is the id; the changed columns follow.
  let assignments =
    list.index_map(changes, fn(change, index) {
      change.column <> " = $" <> int.to_string(index + 2) <> change.cast
    })
  let assignments = case a.token_version != b.token_version {
    True -> ["token_version = token_version + 1", ..assignments]
    False -> assignments
  }
  let sql =
    "UPDATE users SET "
    <> string.join(assignments, ", ")
    <> " WHERE id = $1 RETURNING "
    <> columns

  pog.query(sql)
  |> pog.parameter(pog.int(a.id))
  |> list.fold(changes, _, fn(query, change) {
    pog.parameter(query, change.value)
  })
  |> pog.returning(row_decoder())
  |> pog.execute(db)
  |> postgres.single(entity:, not_found: errors.user_not_found())
}

fn get_by_id(db: pog.Connection, id: Int) -> Result(User, AppError) {
  pog.query("SELECT " <> columns <> " FROM users WHERE id = $1")
  |> pog.parameter(pog.int(id))
  |> pog.returning(row_decoder())
  |> pog.execute(db)
  |> postgres.single(entity:, not_found: errors.user_not_found())
}

fn get_by_email(db: pog.Connection, email: String) -> Result(User, AppError) {
  pog.query("SELECT " <> columns <> " FROM users WHERE email = $1")
  |> pog.parameter(pog.text(email))
  |> pog.returning(row_decoder())
  |> pog.execute(db)
  |> postgres.single(entity:, not_found: errors.user_not_found())
}

fn row_decoder() -> Decoder(User) {
  use id <- decode.field(0, decode.int)
  use name <- decode.field(1, decode.string)
  use email <- decode.field(2, decode.string)
  use password_hash <- decode.field(3, decode.optional(decode.string))
  use img_url <- decode.field(4, decode.optional(decode.string))
  use admin <- decode.field(5, decode.bool)
  use active <- decode.field(6, decode.bool)
  use email_verified <- decode.field(7, decode.bool)
  use source <- decode.field(8, decode.string)
  use metadata <- decode.field(9, decode.optional(decode.string))
  use last_access <- decode.field(10, optional_timestamp())
  use token_version <- decode.field(11, decode.int)
  use created_at <- decode.field(12, pog.timestamp_decoder())
  use updated_at <- decode.field(13, optional_timestamp())
  decode.success(
    user.restore(UserSnapshot(
      id:,
      name:,
      email:,
      password_hash:,
      img_url:,
      admin:,
      active:,
      email_verified:,
      source:,
      metadata:,
      last_access:,
      token_version:,
      created_at:,
      updated_at:,
    )),
  )
}

fn optional_timestamp() -> Decoder(Option(Timestamp)) {
  decode.optional(pog.timestamp_decoder())
}
