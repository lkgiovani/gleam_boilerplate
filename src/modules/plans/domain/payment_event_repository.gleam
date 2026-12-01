import modules/plans/domain/payment_event.{type PaymentEvent}
import shared/domain/error.{type AppError}

/// Stores the webhook event log. Lookups take (gateway name, gateway event id)
/// and fail with NOT_FOUND (`errors.payment_event_not_found`).
pub type PaymentEventRepository {
  PaymentEventRepository(
    /// Stores the event unless (gateway, event id) is already logged.
    add_if_absent: fn(PaymentEvent) -> Result(Nil, AppError),
    /// Loads the event and locks it until the surrounding transaction ends, so
    /// concurrent deliveries are applied once. Must run inside a transaction.
    lock_by_gateway_event_id: fn(String, String) ->
      Result(PaymentEvent, AppError),
    get_by_gateway_event_id: fn(String, String) ->
      Result(PaymentEvent, AppError),
    save: fn(PaymentEvent) -> Result(Nil, AppError),
  )
}
