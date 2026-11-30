import gleam/int
import gleam/option.{Some}
import gleam/time/duration.{type Duration}
import gleam/time/timestamp.{type Timestamp}
import modules/security/domain/user_security_block.{type UserSecurityBlock}

pub type Policy {
  Policy(
    window: Duration,
    critical_threshold: Int,
    high_threshold: Int,
    block_duration: Duration,
  )
}

pub fn default() -> Policy {
  Policy(
    window: duration.hours(1),
    critical_threshold: 3,
    high_threshold: 10,
    block_duration: duration.hours(24),
  )
}

pub fn window_start(policy: Policy, now: Timestamp) -> Timestamp {
  timestamp.add(now, duration.subtract(duration.seconds(0), policy.window))
}

pub fn should_block(
  policy: Policy,
  critical_count: Int,
  user_is_admin: Bool,
) -> Bool {
  !user_is_admin && critical_count >= policy.critical_threshold
}

pub fn new_auto_block(
  policy: Policy,
  user_id: Int,
  critical_count: Int,
  now: Timestamp,
) -> UserSecurityBlock {
  user_security_block.create(
    user_id:,
    reason: "Auto-block: "
      <> int.to_string(critical_count)
      <> " CRITICAL activities in "
      <> format_duration(policy.window),
    suspicious_activity_count: critical_count,
    blocked_at: now,
    blocked_until: Some(timestamp.add(now, policy.block_duration)),
  )
}

pub fn format_duration(d: Duration) -> String {
  let #(total, _) = duration.to_seconds_and_nanoseconds(d)
  let hours = total / 3600
  let minutes = total % 3600 / 60
  let seconds = total % 60
  case hours, minutes {
    0, 0 -> int.to_string(seconds) <> "s"
    0, _ -> int.to_string(minutes) <> "m" <> int.to_string(seconds) <> "s"
    _, _ ->
      int.to_string(hours)
      <> "h"
      <> int.to_string(minutes)
      <> "m"
      <> int.to_string(seconds)
      <> "s"
  }
}
