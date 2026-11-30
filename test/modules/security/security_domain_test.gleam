import gleam/option.{None, Some}
import gleam/time/duration
import gleam/time/timestamp
import modules/security/domain/policy
import modules/security/domain/suspicious_activity.{Critical, High}
import modules/security/domain/user_security_block

const now_seconds = 1_800_000_000

fn now() -> timestamp.Timestamp {
  timestamp.from_unix_seconds(now_seconds)
}

pub fn three_critical_activities_block_a_regular_user_never_an_admin_test() {
  let policy = policy.default()

  assert policy.window_start(policy, now())
    == timestamp.from_unix_seconds(now_seconds - 3600)
  assert !policy.should_block(policy, 2, False)
  assert policy.should_block(policy, 3, False)
  assert !policy.should_block(policy, 50, True)
}

pub fn the_auto_block_lasts_24_hours_and_records_the_count_test() {
  let block = policy.new_auto_block(policy.default(), 42, 3, now())

  assert block.user_id == 42
  assert block.suspicious_activity_count == 3
  assert block.blocked_at == now()
  assert block.blocked_until
    == Some(timestamp.from_unix_seconds(now_seconds + 24 * 3600))
  assert block.reason == "Auto-block: 3 CRITICAL activities in 1h0m0s"
}

pub fn durations_are_formatted_like_go_test() {
  assert policy.format_duration(duration.hours(1)) == "1h0m0s"
  assert policy.format_duration(duration.minutes(90)) == "1h30m0s"
  assert policy.format_duration(duration.minutes(5)) == "5m0s"
  assert policy.format_duration(duration.seconds(42)) == "42s"
}

pub fn a_temporary_block_expires_a_permanent_one_never_does_test() {
  let block = fn(until) {
    user_security_block.create(
      user_id: 1,
      reason: "r",
      suspicious_activity_count: 3,
      blocked_at: now(),
      blocked_until: until,
    )
  }
  let in_hours = fn(hours) { timestamp.add(now(), duration.hours(hours)) }

  let temporary = block(Some(in_hours(1)))
  assert !user_security_block.expired(temporary, now())
  assert user_security_block.expired(temporary, in_hours(2))
  assert !user_security_block.expired(block(None), in_hours(1000))
}

pub fn only_critical_activities_count_towards_an_auto_block_test() {
  let activity = fn(severity) {
    suspicious_activity.record(
      user_id: 42,
      activity_type: suspicious_activity.UnauthorizedAccess,
      severity:,
      endpoint: "/api/test",
      ip_address: None,
      user_agent: None,
      now: now(),
    )
  }

  assert activity(Critical).request_count == 1
  assert suspicious_activity.counts_towards_auto_block(activity(Critical))
  assert !suspicious_activity.counts_towards_auto_block(activity(High))
}
