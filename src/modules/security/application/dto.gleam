import gleam/option.{type Option}
import gleam/time/timestamp.{type Timestamp}
import modules/security/domain/suspicious_activity.{
  type ActivityType, type Severity,
}

pub type RecordActivityInput {
  RecordActivityInput(
    user_id: Int,
    user_is_admin: Bool,
    activity_type: ActivityType,
    severity: Severity,
    endpoint: String,
    ip_address: Option(String),
    user_agent: Option(String),
  )
}

pub type CheckBlockInput {
  CheckBlockInput(user_id: Int)
}

pub type CheckBlockOutput {
  CheckBlockOutput(
    blocked: Bool,
    reason: String,
    blocked_until: Option(Timestamp),
  )
}

pub type UnblockUserInput {
  UnblockUserInput(user_id: Int, unblocked_by: Int)
}
