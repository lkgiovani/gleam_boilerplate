import gleam/dynamic/decode.{type Decoder}
import gleam/option.{type Option, None, Some}
import gleam/time/timestamp.{type Timestamp}
import modules/security/domain/errors
import modules/security/domain/security_repository.{
  type BlockOutcome, type SecurityRepository, AlreadyBlocked, Blocked,
  SecurityRepository,
}
import modules/security/domain/suspicious_activity.{
  type Severity, type SuspiciousActivity,
}
import modules/security/domain/user_security_block.{
  type UserSecurityBlock, UserSecurityBlock,
}
import pog
import shared/domain/error.{type AppError}
import shared/infra/persistence/postgres

const active_block_index = "idx_unique_active_block"

const block_entity = "UserSecurityBlock"

pub fn new(db: pog.Connection) -> SecurityRepository {
  SecurityRepository(
    create_suspicious_activity: create_suspicious_activity(db, _),
    count_by_user_and_severity: fn(user_id, severity, since) {
      count_by_user_and_severity(db, user_id, severity, since)
    },
    block_user: block_user(db, _),
    get_active_block: get_active_block(db, _),
    unblock_user: fn(user_id, unblocked_by) {
      lift_active_block(db, user_id, Some(unblocked_by))
      |> postgres.affected_one(
        entity: block_entity,
        not_found: errors.no_active_block(),
      )
    },
    auto_unblock: fn(user_id) {
      lift_active_block(db, user_id, None)
      |> postgres.done(entity: block_entity)
    },
  )
}

fn create_suspicious_activity(
  db: pog.Connection,
  activity: SuspiciousActivity,
) -> Result(Nil, AppError) {
  pog.query(
    "INSERT INTO suspicious_activities
       (user_id, activity_type, endpoint, ip_address, user_agent, request_count, severity, created_at)
     VALUES ($1, $2, $3, $4, $5, $6, $7, $8)",
  )
  |> pog.parameter(pog.int(activity.user_id))
  |> pog.parameter(
    pog.text(suspicious_activity.activity_type_to_string(activity.activity_type)),
  )
  |> pog.parameter(pog.text(activity.endpoint))
  |> pog.parameter(pog.nullable(pog.text, activity.ip_address))
  |> pog.parameter(pog.nullable(pog.text, activity.user_agent))
  |> pog.parameter(pog.int(activity.request_count))
  |> pog.parameter(
    pog.text(suspicious_activity.severity_to_string(activity.severity)),
  )
  |> pog.parameter(pog.timestamp(activity.created_at))
  |> pog.execute(db)
  |> postgres.done(entity: "SuspiciousActivity")
}

fn count_by_user_and_severity(
  db: pog.Connection,
  user_id: Int,
  severity: Severity,
  since: Timestamp,
) -> Result(Int, AppError) {
  pog.query(
    "SELECT count(*) FROM suspicious_activities
     WHERE user_id = $1 AND severity = $2 AND created_at >= $3",
  )
  |> pog.parameter(pog.int(user_id))
  |> pog.parameter(pog.text(suspicious_activity.severity_to_string(severity)))
  |> pog.parameter(pog.timestamp(since))
  |> pog.returning(decode.field(0, decode.int, decode.success))
  |> pog.execute(db)
  |> postgres.single(
    entity: "SuspiciousActivity",
    not_found: errors.no_active_block(),
  )
}

fn block_user(
  db: pog.Connection,
  block: UserSecurityBlock,
) -> Result(BlockOutcome, AppError) {
  let result =
    pog.query(
      "INSERT INTO user_security_blocks
         (user_id, reason, suspicious_activity_count, blocked_at, blocked_until, unblocked_at, unblocked_by, notes)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8)",
    )
    |> pog.parameter(pog.int(block.user_id))
    |> pog.parameter(pog.text(block.reason))
    |> pog.parameter(pog.int(block.suspicious_activity_count))
    |> pog.parameter(pog.timestamp(block.blocked_at))
    |> pog.parameter(pog.nullable(pog.timestamp, block.blocked_until))
    |> pog.parameter(pog.nullable(pog.timestamp, block.unblocked_at))
    |> pog.parameter(pog.nullable(pog.int, block.unblocked_by))
    |> pog.parameter(pog.nullable(pog.text, block.notes))
    |> pog.execute(db)

  case result {
    Ok(_) -> Ok(Blocked)
    Error(pog.ConstraintViolated(constraint:, ..))
      if constraint == active_block_index
    -> Ok(AlreadyBlocked)
    Error(err) -> Error(postgres.to_app_error(err, block_entity))
  }
}

fn get_active_block(
  db: pog.Connection,
  user_id: Int,
) -> Result(UserSecurityBlock, AppError) {
  pog.query(
    "SELECT id, user_id, reason, suspicious_activity_count,
            blocked_at AT TIME ZONE 'UTC', blocked_until AT TIME ZONE 'UTC',
            unblocked_at AT TIME ZONE 'UTC', unblocked_by, notes
     FROM user_security_blocks WHERE user_id = $1 AND unblocked_at IS NULL",
  )
  |> pog.parameter(pog.int(user_id))
  |> pog.returning(block_row())
  |> pog.execute(db)
  |> postgres.single(entity: block_entity, not_found: errors.no_active_block())
}

fn lift_active_block(
  db: pog.Connection,
  user_id: Int,
  unblocked_by: Option(Int),
) -> Result(pog.Returned(Nil), pog.QueryError) {
  pog.query(
    "UPDATE user_security_blocks SET unblocked_at = $2, unblocked_by = $3
     WHERE user_id = $1 AND unblocked_at IS NULL",
  )
  |> pog.parameter(pog.int(user_id))
  |> pog.parameter(pog.timestamp(timestamp.system_time()))
  |> pog.parameter(pog.nullable(pog.int, unblocked_by))
  |> pog.execute(db)
}

fn block_row() -> Decoder(UserSecurityBlock) {
  let optional_timestamp = decode.optional(pog.timestamp_decoder())
  use id <- decode.field(0, decode.int)
  use user_id <- decode.field(1, decode.int)
  use reason <- decode.field(2, decode.string)
  use suspicious_activity_count <- decode.field(3, decode.int)
  use blocked_at <- decode.field(4, pog.timestamp_decoder())
  use blocked_until <- decode.field(5, optional_timestamp)
  use unblocked_at <- decode.field(6, optional_timestamp)
  use unblocked_by <- decode.field(7, decode.optional(decode.int))
  use notes <- decode.field(8, decode.optional(decode.string))
  decode.success(UserSecurityBlock(
    id:,
    user_id:,
    reason:,
    suspicious_activity_count:,
    blocked_at:,
    blocked_until:,
    unblocked_at:,
    unblocked_by:,
    notes:,
  ))
}
