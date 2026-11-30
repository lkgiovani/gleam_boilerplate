import gleam/result
import modules/security/application/dto.{
  type CheckBlockInput, type CheckBlockOutput, type RecordActivityInput,
  CheckBlockInput, RecordActivityInput,
}
import modules/security/contract/security.{
  type ActivityReporter, type BlockChecker, ActivityReporter, BlockChecker,
  BlockStatus,
}
import modules/security/domain/suspicious_activity
import shared/domain/error.{type AppError}

pub fn block_checker(
  check_block: fn(CheckBlockInput) -> Result(CheckBlockOutput, AppError),
) -> BlockChecker {
  BlockChecker(is_blocked: fn(user_id) {
    use output <- result.map(check_block(CheckBlockInput(user_id:)))
    BlockStatus(
      blocked: output.blocked,
      reason: output.reason,
      blocked_until: output.blocked_until,
    )
  })
}

pub fn activity_reporter(
  record_activity: fn(RecordActivityInput) -> Result(Nil, AppError),
) -> ActivityReporter {
  ActivityReporter(report: fn(activity) {
    record_activity(RecordActivityInput(
      user_id: activity.user_id,
      user_is_admin: activity.user_is_admin,
      activity_type: activity_type(activity.activity_type),
      severity: severity(activity.severity),
      endpoint: activity.endpoint,
      ip_address: activity.ip_address,
      user_agent: activity.user_agent,
    ))
  })
}

fn activity_type(
  reported: security.ActivityType,
) -> suspicious_activity.ActivityType {
  case reported {
    security.RateLimitExceeded -> suspicious_activity.RateLimitExceeded
    security.MassCreation -> suspicious_activity.MassCreation
    security.PatternAbuse -> suspicious_activity.PatternAbuse
    security.InvalidDataAttempts -> suspicious_activity.InvalidDataAttempts
    security.UnauthorizedAccess -> suspicious_activity.UnauthorizedAccess
    security.SuspiciousPattern -> suspicious_activity.SuspiciousPattern
    security.AutomatedBehavior -> suspicious_activity.AutomatedBehavior
  }
}

fn severity(reported: security.Severity) -> suspicious_activity.Severity {
  case reported {
    security.Low -> suspicious_activity.Low
    security.Medium -> suspicious_activity.Medium
    security.High -> suspicious_activity.High
    security.Critical -> suspicious_activity.Critical
  }
}
