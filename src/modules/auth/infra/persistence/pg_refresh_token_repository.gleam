import gleam/dynamic/decode.{type Decoder}
import gleam/time/timestamp.{type Timestamp}
import modules/auth/domain/errors
import modules/auth/domain/refresh_token.{
  type RefreshToken, RefreshTokenSnapshot,
}
import modules/auth/domain/refresh_token_repository.{
  type RefreshTokenRepository, RefreshTokenRepository,
}
import pog
import shared/domain/error.{type AppError}
import shared/infra/persistence/postgres

const entity = "RefreshToken"

const columns =
  "id::text, user_id, user_email, device_id, jti, family_id::text, token_hash, expires_at, created_at, used, used_at, rotated_from::text, revoked_at, user_agent, ip_address"

pub fn new(db: pog.Connection) -> RefreshTokenRepository {
  RefreshTokenRepository(
    add: add(db, _),
    save: save(db, _),
    lock_by_token_hash: lock_by_token_hash(db, _),
    revoke_family: fn(family_id, at) {
      revoke_where(db, "family_id = $1::text::uuid", pog.text(family_id), at)
    },
    revoke_all_for_user: fn(user_id, at) {
      revoke_where(db, "user_id = $1", pog.int(user_id), at)
    },
    purge_expired: purge_expired(db, _),
  )
}

/// An expired token can no longer be exchanged nor replayed: its row is only
/// dead weight.
fn purge_expired(
  db: pog.Connection,
  before: Timestamp,
) -> Result(Int, AppError) {
  pog.query("DELETE FROM refresh_tokens WHERE expires_at < $1")
  |> pog.parameter(pog.timestamp(before))
  |> pog.execute(db)
  |> postgres.count(entity:)
}

fn add(db: pog.Connection, token: RefreshToken) -> Result(Nil, AppError) {
  let s = refresh_token.snapshot(token)
  pog.query(
    "INSERT INTO refresh_tokens (id, user_id, user_email, device_id, jti, family_id, token_hash,
       expires_at, created_at, used, used_at, rotated_from, revoked_at, user_agent, ip_address)
     VALUES ($1::text::uuid, $2, $3, $4, $5, $6::text::uuid, $7, $8, $9, $10, $11,
       $12::text::uuid, $13, $14, $15)",
  )
  |> pog.parameter(pog.text(s.id))
  |> pog.parameter(pog.int(s.user_id))
  |> pog.parameter(pog.text(s.user_email))
  |> pog.parameter(pog.text(s.device_id))
  |> pog.parameter(pog.text(s.jti))
  |> pog.parameter(pog.text(s.family_id))
  |> pog.parameter(pog.text(s.token_hash))
  |> pog.parameter(pog.timestamp(s.expires_at))
  |> pog.parameter(pog.timestamp(s.created_at))
  |> pog.parameter(pog.bool(s.used))
  |> pog.parameter(pog.nullable(pog.timestamp, s.used_at))
  |> pog.parameter(pog.nullable(pog.text, s.rotated_from))
  |> pog.parameter(pog.nullable(pog.timestamp, s.revoked_at))
  |> pog.parameter(pog.nullable(pog.text, s.user_agent))
  |> pog.parameter(pog.nullable(pog.text, s.ip_address))
  |> pog.execute(db)
  |> postgres.done(entity:)
}

fn save(db: pog.Connection, token: RefreshToken) -> Result(Nil, AppError) {
  let s = refresh_token.snapshot(token)
  pog.query(
    "UPDATE refresh_tokens SET used = $2, used_at = $3, revoked_at = $4
     WHERE id = $1::text::uuid",
  )
  |> pog.parameter(pog.text(s.id))
  |> pog.parameter(pog.bool(s.used))
  |> pog.parameter(pog.nullable(pog.timestamp, s.used_at))
  |> pog.parameter(pog.nullable(pog.timestamp, s.revoked_at))
  |> pog.execute(db)
  |> postgres.affected_one(
    entity:,
    not_found: errors.refresh_token_storage_not_found(),
  )
}

fn lock_by_token_hash(
  db: pog.Connection,
  token_hash: String,
) -> Result(RefreshToken, AppError) {
  pog.query(
    "SELECT "
    <> columns
    <> " FROM refresh_tokens WHERE token_hash = $1 FOR UPDATE",
  )
  |> pog.parameter(pog.text(token_hash))
  |> pog.returning(row_decoder())
  |> pog.execute(db)
  |> postgres.single(
    entity:,
    not_found: errors.refresh_token_storage_not_found(),
  )
}

fn revoke_where(
  db: pog.Connection,
  condition: String,
  value: pog.Value,
  at: Timestamp,
) -> Result(Nil, AppError) {
  pog.query(
    "UPDATE refresh_tokens SET revoked_at = $2 WHERE "
    <> condition
    <> " AND revoked_at IS NULL",
  )
  |> pog.parameter(value)
  |> pog.parameter(pog.timestamp(at))
  |> pog.execute(db)
  |> postgres.done(entity:)
}

fn row_decoder() -> Decoder(RefreshToken) {
  use id <- decode.field(0, decode.string)
  use user_id <- decode.field(1, decode.int)
  use user_email <- decode.field(2, decode.string)
  use device_id <- decode.field(3, decode.string)
  use jti <- decode.field(4, decode.string)
  use family_id <- decode.field(5, decode.string)
  use token_hash <- decode.field(6, decode.string)
  use expires_at <- decode.field(7, pog.timestamp_decoder())
  use created_at <- decode.field(8, pog.timestamp_decoder())
  use used <- decode.field(9, decode.bool)
  use used_at <- decode.field(10, decode.optional(pog.timestamp_decoder()))
  use rotated_from <- decode.field(11, decode.optional(decode.string))
  use revoked_at <- decode.field(12, decode.optional(pog.timestamp_decoder()))
  use user_agent <- decode.field(13, decode.optional(decode.string))
  use ip_address <- decode.field(14, decode.optional(decode.string))
  decode.success(
    refresh_token.restore(RefreshTokenSnapshot(
      id:,
      user_id:,
      user_email:,
      device_id:,
      jti:,
      family_id:,
      token_hash:,
      expires_at:,
      created_at:,
      used:,
      used_at:,
      rotated_from:,
      revoked_at:,
      user_agent:,
      ip_address:,
    )),
  )
}
