import gleam/option.{type Option}
import gleam/time/timestamp.{type Timestamp}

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

pub type SuspiciousActivity {
  SuspiciousActivity(
    id: Int,
    user_id: Int,
    activity_type: ActivityType,
    severity: Severity,
    endpoint: String,
    ip_address: Option(String),
    user_agent: Option(String),
    request_count: Int,
    created_at: Timestamp,
  )
}

pub fn record(
  user_id user_id: Int,
  activity_type activity_type: ActivityType,
  severity severity: Severity,
  endpoint endpoint: String,
  ip_address ip_address: Option(String),
  user_agent user_agent: Option(String),
  now now: Timestamp,
) -> SuspiciousActivity {
  SuspiciousActivity(
    id: 0,
    user_id:,
    activity_type:,
    severity:,
    endpoint:,
    ip_address:,
    user_agent:,
    request_count: 1,
    created_at: now,
  )
}

pub fn counts_towards_auto_block(activity: SuspiciousActivity) -> Bool {
  activity.severity == Critical
}

pub fn activity_type_to_string(activity_type: ActivityType) -> String {
  case activity_type {
    RateLimitExceeded -> "RATE_LIMIT_EXCEEDED"
    MassCreation -> "MASS_CREATION"
    PatternAbuse -> "PATTERN_ABUSE"
    InvalidDataAttempts -> "INVALID_DATA_ATTEMPTS"
    UnauthorizedAccess -> "UNAUTHORIZED_ACCESS"
    SuspiciousPattern -> "SUSPICIOUS_PATTERN"
    AutomatedBehavior -> "AUTOMATED_BEHAVIOR"
  }
}

pub fn severity_to_string(severity: Severity) -> String {
  case severity {
    Low -> "LOW"
    Medium -> "MEDIUM"
    High -> "HIGH"
    Critical -> "CRITICAL"
  }
}
