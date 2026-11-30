import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/time/timestamp.{type Timestamp}

pub type UserSecurityBlock {
  UserSecurityBlock(
    id: Int,
    user_id: Int,
    reason: String,
    suspicious_activity_count: Int,
    blocked_at: Timestamp,
    blocked_until: Option(Timestamp),
    unblocked_at: Option(Timestamp),
    unblocked_by: Option(Int),
    notes: Option(String),
  )
}

pub fn create(
  user_id user_id: Int,
  reason reason: String,
  suspicious_activity_count suspicious_activity_count: Int,
  blocked_at blocked_at: Timestamp,
  blocked_until blocked_until: Option(Timestamp),
) -> UserSecurityBlock {
  UserSecurityBlock(
    id: 0,
    user_id:,
    reason:,
    suspicious_activity_count:,
    blocked_at:,
    blocked_until:,
    unblocked_at: None,
    unblocked_by: None,
    notes: None,
  )
}

pub fn expired(block: UserSecurityBlock, now: Timestamp) -> Bool {
  case block.blocked_until {
    Some(until) -> timestamp.compare(until, now) == order.Lt
    None -> False
  }
}
