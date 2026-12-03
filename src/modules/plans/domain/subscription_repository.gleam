import gleam/time/timestamp.{type Timestamp}
import modules/plans/domain/subscription.{type Subscription}
import shared/domain/error.{type AppError}

/// Stores subscriptions. Lookups fail with NOT_FOUND when nothing matches.
pub type SubscriptionRepository {
  SubscriptionRepository(
    add: fn(Subscription) -> Result(Subscription, AppError),
    save: fn(Subscription) -> Result(Subscription, AppError),
    get_by_id: fn(Int) -> Result(Subscription, AppError),
    /// The subscription that currently grants the user access (active or
    /// trialing).
    get_active_by_user_id: fn(Int) -> Result(Subscription, AppError),
    /// (gateway name, gateway subscription id)
    get_by_gateway_subscription_id: fn(String, String) ->
      Result(Subscription, AppError),
    /// The subscription a checkout session created: (gateway name, session id).
    get_by_checkout_session_id: fn(String, String) ->
      Result(Subscription, AppError),
    /// The customer's subscription still alive at the gateway, including a
    /// checkout in progress: (gateway name, gateway customer id).
    get_open_by_gateway_customer_id: fn(String, String) ->
      Result(Subscription, AppError),
    /// Marks expired the checkouts still incomplete that started before the
    /// instant. Returns how many.
    expire_incomplete_before: fn(Timestamp) -> Result(Int, AppError),
  )
}
