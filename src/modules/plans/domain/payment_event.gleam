import gleam/option.{type Option, None, Some}
import gleam/time/timestamp.{type Timestamp}

/// The log entry of a gateway webhook event. It makes webhook handling
/// idempotent: an event is applied at most once.
pub type PaymentEvent {
  PaymentEvent(
    id: Int,
    gateway_event_id: String,
    gateway_name: String,
    event_type: String,
    subscription_id: Option(Int),
    user_id: Option(Int),
    /// The event as the gateway sent it (JSON text), kept for auditing.
    payload: String,
    processed: Bool,
    processed_at: Option(Timestamp),
    error: Option(String),
    created_at: Timestamp,
  )
}

/// The log entry of an incoming event. A missing payload is stored as `{}`.
pub fn create(
  gateway_name gateway_name: String,
  gateway_event_id gateway_event_id: String,
  event_type event_type: String,
  payload payload: String,
) -> PaymentEvent {
  PaymentEvent(
    id: 0,
    gateway_event_id:,
    gateway_name:,
    event_type:,
    subscription_id: None,
    user_id: None,
    payload: case payload {
      "" -> "{}"
      _ -> payload
    },
    processed: False,
    processed_at: None,
    error: None,
    created_at: timestamp.system_time(),
  )
}

/// The event was applied.
pub fn mark_processed(event: PaymentEvent, now: Timestamp) -> PaymentEvent {
  PaymentEvent(..event, processed: True, processed_at: Some(now), error: None)
}

/// Applying the event failed. It stays unprocessed so the gateway retry applies
/// it again.
pub fn mark_failed(event: PaymentEvent, reason: String) -> PaymentEvent {
  PaymentEvent(
    ..event,
    processed: False,
    processed_at: None,
    error: Some(reason),
  )
}
