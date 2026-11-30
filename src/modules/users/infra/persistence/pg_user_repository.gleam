import gleam/dynamic/decode.{type Decoder}
import gleam/option.{type Option}
import gleam/time/timestamp.{type Timestamp}
import modules/users/domain/errors
import modules/users/domain/user.{type User, UserSnapshot}
import modules/users/domain/user_repository.{type UserRepository, UserRepository}
import pog
import shared/domain/error.{type AppError}
import shared/infra/persistence/postgres

const entity = "User"

const columns =
  "id, name, email, password, img_url, admin, active, email_verified, source, metadata::text, last_access, created_at, updated_at"

pub fn new(db: pog.Connection) -> UserRepository {
  UserRepository(
    add: add(db, _),
    save: save(db, _),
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

fn save(db: pog.Connection, changed: User) -> Result(User, AppError) {
  let s = user.snapshot(changed)
  let sql = "
    UPDATE users
       SET name = $2, email = $3, password = $4, img_url = $5, admin = $6, active = $7,
           email_verified = $8, source = $9, metadata = $10::text::jsonb,
           last_access = $11, updated_at = $12
     WHERE id = $1
    RETURNING " <> columns

  pog.query(sql)
  |> pog.parameter(pog.int(s.id))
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
  |> pog.parameter(pog.timestamp(timestamp.system_time()))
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
  use created_at <- decode.field(11, pog.timestamp_decoder())
  use updated_at <- decode.field(12, optional_timestamp())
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
      created_at:,
      updated_at:,
    )),
  )
}

fn optional_timestamp() -> Decoder(Option(Timestamp)) {
  decode.optional(pog.timestamp_decoder())
}
