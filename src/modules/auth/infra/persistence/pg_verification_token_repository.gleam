import gleam/dynamic/decode.{type Decoder}
import modules/auth/domain/email_verification_token.{
  type EmailVerificationToken, EmailVerificationSnapshot,
}
import modules/auth/domain/errors
import modules/auth/domain/password_reset_token.{
  type PasswordResetToken, PasswordResetSnapshot,
}
import modules/auth/domain/verification_token_repository.{
  type VerificationTokenRepository, VerificationTokenRepository,
}
import pog
import shared/domain/error.{type AppError}
import shared/infra/persistence/postgres

pub fn new(db: pog.Connection) -> VerificationTokenRepository {
  VerificationTokenRepository(
    add_email_token: add_email_token(db, _),
    lock_email_token: lock_email_token(db, _),
    save_email_token: save_email_token(db, _),
    add_password_reset_token: add_password_reset_token(db, _),
    lock_password_reset_token: lock_password_reset_token(db, _),
    save_password_reset_token: save_password_reset_token(db, _),
  )
}

const email_entity = "EmailVerificationToken"

fn add_email_token(
  db: pog.Connection,
  token: EmailVerificationToken,
) -> Result(Nil, AppError) {
  let s = email_verification_token.snapshot(token)
  pog.query(
    "INSERT INTO email_verification_tokens (user_id, email, token, expires_at, verified_at, used, created_at)
     VALUES ($1, $2, $3, $4, $5, $6, $7)",
  )
  |> pog.parameter(pog.int(s.user_id))
  |> pog.parameter(pog.text(s.email))
  |> pog.parameter(pog.text(s.token))
  |> pog.parameter(pog.timestamp(s.expires_at))
  |> pog.parameter(pog.nullable(pog.timestamp, s.verified_at))
  |> pog.parameter(pog.bool(s.used))
  |> pog.parameter(pog.timestamp(s.created_at))
  |> pog.execute(db)
  |> postgres.done(entity: email_entity)
}

fn lock_email_token(
  db: pog.Connection,
  token: String,
) -> Result(EmailVerificationToken, AppError) {
  pog.query(
    "SELECT id, user_id, email, token, expires_at AT TIME ZONE 'UTC',
            verified_at AT TIME ZONE 'UTC', used, created_at AT TIME ZONE 'UTC'
     FROM email_verification_tokens WHERE token = $1 FOR UPDATE",
  )
  |> pog.parameter(pog.text(token))
  |> pog.returning(email_row())
  |> pog.execute(db)
  |> postgres.single(
    entity: email_entity,
    not_found: errors.email_verification_token_not_found(),
  )
}

fn save_email_token(
  db: pog.Connection,
  token: EmailVerificationToken,
) -> Result(Nil, AppError) {
  let s = email_verification_token.snapshot(token)
  pog.query(
    "UPDATE email_verification_tokens SET used = $2, verified_at = $3 WHERE id = $1",
  )
  |> pog.parameter(pog.int(s.id))
  |> pog.parameter(pog.bool(s.used))
  |> pog.parameter(pog.nullable(pog.timestamp, s.verified_at))
  |> pog.execute(db)
  |> postgres.affected_one(
    entity: email_entity,
    not_found: errors.email_verification_token_not_found(),
  )
}

fn email_row() -> Decoder(EmailVerificationToken) {
  use id <- decode.field(0, decode.int)
  use user_id <- decode.field(1, decode.int)
  use email <- decode.field(2, decode.string)
  use token <- decode.field(3, decode.string)
  use expires_at <- decode.field(4, pog.timestamp_decoder())
  use verified_at <- decode.field(5, decode.optional(pog.timestamp_decoder()))
  use used <- decode.field(6, decode.bool)
  use created_at <- decode.field(7, pog.timestamp_decoder())
  decode.success(
    email_verification_token.restore(EmailVerificationSnapshot(
      id:,
      user_id:,
      email:,
      token:,
      expires_at:,
      verified_at:,
      used:,
      created_at:,
    )),
  )
}

const reset_entity = "PasswordResetToken"

fn add_password_reset_token(
  db: pog.Connection,
  token: PasswordResetToken,
) -> Result(Nil, AppError) {
  let s = password_reset_token.snapshot(token)
  pog.query(
    "INSERT INTO password_reset_tokens (user_id, email, token, expires_at, used, used_at, created_at)
     VALUES ($1, $2, $3, $4, $5, $6, $7)",
  )
  |> pog.parameter(pog.int(s.user_id))
  |> pog.parameter(pog.text(s.email))
  |> pog.parameter(pog.text(s.token))
  |> pog.parameter(pog.timestamp(s.expires_at))
  |> pog.parameter(pog.bool(s.used))
  |> pog.parameter(pog.nullable(pog.timestamp, s.used_at))
  |> pog.parameter(pog.timestamp(s.created_at))
  |> pog.execute(db)
  |> postgres.done(entity: reset_entity)
}

fn lock_password_reset_token(
  db: pog.Connection,
  token: String,
) -> Result(PasswordResetToken, AppError) {
  pog.query(
    "SELECT id, user_id, email, token, expires_at AT TIME ZONE 'UTC', used,
            used_at AT TIME ZONE 'UTC', created_at AT TIME ZONE 'UTC'
     FROM password_reset_tokens WHERE token = $1 FOR UPDATE",
  )
  |> pog.parameter(pog.text(token))
  |> pog.returning(reset_row())
  |> pog.execute(db)
  |> postgres.single(
    entity: reset_entity,
    not_found: errors.password_reset_token_not_found(),
  )
}

fn save_password_reset_token(
  db: pog.Connection,
  token: PasswordResetToken,
) -> Result(Nil, AppError) {
  let s = password_reset_token.snapshot(token)
  pog.query(
    "UPDATE password_reset_tokens SET used = $2, used_at = $3 WHERE id = $1",
  )
  |> pog.parameter(pog.int(s.id))
  |> pog.parameter(pog.bool(s.used))
  |> pog.parameter(pog.nullable(pog.timestamp, s.used_at))
  |> pog.execute(db)
  |> postgres.affected_one(
    entity: reset_entity,
    not_found: errors.password_reset_token_not_found(),
  )
}

fn reset_row() -> Decoder(PasswordResetToken) {
  use id <- decode.field(0, decode.int)
  use user_id <- decode.field(1, decode.int)
  use email <- decode.field(2, decode.string)
  use token <- decode.field(3, decode.string)
  use expires_at <- decode.field(4, pog.timestamp_decoder())
  use used <- decode.field(5, decode.bool)
  use used_at <- decode.field(6, decode.optional(pog.timestamp_decoder()))
  use created_at <- decode.field(7, pog.timestamp_decoder())
  decode.success(
    password_reset_token.restore(PasswordResetSnapshot(
      id:,
      user_id:,
      email:,
      token:,
      expires_at:,
      used:,
      used_at:,
      created_at:,
    )),
  )
}
