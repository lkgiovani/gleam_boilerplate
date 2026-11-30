import gleam/time/timestamp.{type Timestamp}
import modules/security/domain/suspicious_activity.{
  type Severity, type SuspiciousActivity,
}
import modules/security/domain/user_security_block.{type UserSecurityBlock}
import shared/domain/error.{type AppError}

pub type BlockOutcome {
  Blocked
  AlreadyBlocked
}

pub type SecurityRepository {
  SecurityRepository(
    create_suspicious_activity: fn(SuspiciousActivity) -> Result(Nil, AppError),
    count_by_user_and_severity: fn(Int, Severity, Timestamp) ->
      Result(Int, AppError),
    block_user: fn(UserSecurityBlock) -> Result(BlockOutcome, AppError),
    get_active_block: fn(Int) -> Result(UserSecurityBlock, AppError),
    unblock_user: fn(Int, Int) -> Result(Nil, AppError),
    auto_unblock: fn(Int) -> Result(Nil, AppError),
  )
}
