import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/time/timestamp
import modules/security/domain/errors
import modules/security/domain/security_repository.{
  type SecurityRepository, AlreadyBlocked, Blocked, SecurityRepository,
}
import modules/security/domain/suspicious_activity.{
  type SuspiciousActivity, SuspiciousActivity,
}
import modules/security/domain/user_security_block.{
  type UserSecurityBlock, UserSecurityBlock,
}
import shared/domain/error.{type AppError}
import support/table.{type Table}

pub type SecurityTables {
  SecurityTables(
    activities: Table(SuspiciousActivity),
    blocks: Table(UserSecurityBlock),
  )
}

pub fn tables() -> SecurityTables {
  SecurityTables(activities: table.new(), blocks: table.new())
}

pub fn new(tables: SecurityTables) -> SecurityRepository {
  SecurityRepository(
    create_suspicious_activity: fn(activity) {
      let id = table.next_id(tables.activities)
      table.put(
        tables.activities,
        int.to_string(id),
        SuspiciousActivity(..activity, id:),
      )
      Ok(Nil)
    },
    count_by_user_and_severity: fn(user_id, severity, since) {
      table.values(tables.activities)
      |> list.count(fn(activity) {
        activity.user_id == user_id
        && activity.severity == severity
        && timestamp.compare(activity.created_at, since) != order.Lt
      })
      |> Ok
    },
    block_user: fn(block) {
      case active_block(tables, block.user_id) {
        Ok(_) -> Ok(AlreadyBlocked)
        Error(_) -> {
          let id = table.next_id(tables.blocks)
          table.put(
            tables.blocks,
            int.to_string(id),
            UserSecurityBlock(..block, id:),
          )
          Ok(Blocked)
        }
      }
    },
    get_active_block: active_block(tables, _),
    unblock_user: fn(user_id, unblocked_by) {
      lift(tables, user_id, Some(unblocked_by))
    },
    auto_unblock: fn(user_id) {
      lift(tables, user_id, None) |> result.unwrap(Nil) |> Ok
    },
  )
}

fn active_block(
  tables: SecurityTables,
  user_id: Int,
) -> Result(UserSecurityBlock, AppError) {
  table.values(tables.blocks)
  |> list.find(fn(block) {
    block.user_id == user_id && option.is_none(block.unblocked_at)
  })
  |> result.replace_error(errors.no_active_block())
}

fn lift(
  tables: SecurityTables,
  user_id: Int,
  unblocked_by: Option(Int),
) -> Result(Nil, AppError) {
  use block <- result.map(active_block(tables, user_id))
  table.put(
    tables.blocks,
    int.to_string(block.id),
    UserSecurityBlock(
      ..block,
      unblocked_at: Some(timestamp.system_time()),
      unblocked_by:,
    ),
  )
}
