import gleam/option.{type Option}
import gleam/time/timestamp.{type Timestamp}
import shared/domain/error.{type AppError}

pub type BlockStatus {
  BlockStatus(blocked: Bool, reason: String, blocked_until: Option(Timestamp))
}

pub type BlockChecker {
  BlockChecker(is_blocked: fn(Int) -> Result(BlockStatus, AppError))
}

pub type ActivityType {
  RateLimitExceeded
  MassCreation
  PatternAbuse
  InvalidDataAttempts
  UnauthorizedAccess
  SuspiciousPattern
  AutomatedBehavior
}

pub type Severity {
  Low
  Medium
  High
  Critical
}

pub type Activity {
  Activity(
    user_id: Int,
    user_is_admin: Bool,
    activity_type: ActivityType,
    severity: Severity,
    endpoint: String,
    ip_address: Option(String),
    user_agent: Option(String),
  )
}

pub type ActivityReporter {
  ActivityReporter(report: fn(Activity) -> Result(Nil, AppError))
}
