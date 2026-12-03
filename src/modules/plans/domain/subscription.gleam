import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/time/timestamp.{type Timestamp}

/// The local state of a subscription. Gateway adapters translate their own
/// vocabulary into these values.
pub type SubscriptionStatus {
  Active
  Trialing
  PastDue
  Canceled
  Incomplete
  Expired
}

/// Statuses that entitle the user to the plan.
pub const entitled_statuses = [Active, Trialing]

/// Statuses of a subscription still alive at the gateway (a checkout in
/// progress or a running subscription).
pub const open_statuses = [Active, Trialing, PastDue, Incomplete]

pub type SubscriptionSnapshot {
  SubscriptionSnapshot(
    id: Int,
    user_id: Int,
    plan_id: Int,
    status: SubscriptionStatus,
    gateway_subscription_id: Option(String),
    gateway_customer_id: Option(String),
    /// The checkout session that created the subscription: identifies which
    /// pending subscription was paid.
    checkout_session_id: Option(String),
    gateway_name: String,
    current_period_start: Option(Timestamp),
    current_period_end: Option(Timestamp),
    cancel_at_period_end: Bool,
    canceled_at: Option(Timestamp),
    trial_end: Option(Timestamp),
    /// When the latest gateway event applied to it happened.
    last_event_at: Option(Timestamp),
    created_at: Timestamp,
    updated_at: Option(Timestamp),
  )
}

/// A user's subscription to a plan. The payment gateway is the source of truth
/// for billing facts; the functions below record those facts and keep the local
/// state consistent.
pub opaque type Subscription {
  Subscription(state: SubscriptionSnapshot)
}

pub fn grants_access(status: SubscriptionStatus) -> Bool {
  list.contains(entitled_statuses, status)
}

pub fn status_to_string(status: SubscriptionStatus) -> String {
  case status {
    Active -> "active"
    Trialing -> "trialing"
    PastDue -> "past_due"
    Canceled -> "canceled"
    Incomplete -> "incomplete"
    Expired -> "expired"
  }
}

pub fn status_from_string(raw: String) -> Result(SubscriptionStatus, Nil) {
  case raw {
    "active" -> Ok(Active)
    "trialing" -> Ok(Trialing)
    "past_due" -> Ok(PastDue)
    "canceled" -> Ok(Canceled)
    "incomplete" -> Ok(Incomplete)
    "expired" -> Ok(Expired)
    _ -> Error(Nil)
  }
}

/// The subscription that waits for a gateway checkout session to complete.
pub fn start_checkout(
  user_id user_id: Int,
  plan_id plan_id: Int,
  gateway_name gateway_name: String,
  gateway_customer_id gateway_customer_id: String,
  checkout_session_id checkout_session_id: Option(String),
) -> Subscription {
  Subscription(SubscriptionSnapshot(
    id: 0,
    user_id:,
    plan_id:,
    status: Incomplete,
    gateway_subscription_id: None,
    gateway_customer_id: Some(gateway_customer_id),
    checkout_session_id: present(checkout_session_id),
    gateway_name:,
    current_period_start: None,
    current_period_end: None,
    cancel_at_period_end: False,
    canceled_at: None,
    trial_end: None,
    last_event_at: None,
    created_at: timestamp.system_time(),
    updated_at: None,
  ))
}

/// Rebuilds a subscription from storage. For repositories only.
pub fn restore(snapshot: SubscriptionSnapshot) -> Subscription {
  Subscription(snapshot)
}

pub fn snapshot(subscription: Subscription) -> SubscriptionSnapshot {
  subscription.state
}

pub fn id(subscription: Subscription) -> Int {
  subscription.state.id
}

pub fn user_id(subscription: Subscription) -> Int {
  subscription.state.user_id
}

pub fn plan_id(subscription: Subscription) -> Int {
  subscription.state.plan_id
}

pub fn status(subscription: Subscription) -> SubscriptionStatus {
  subscription.state.status
}

/// The gateway reference, once the checkout completed.
pub fn gateway_subscription_id(subscription: Subscription) -> Option(String) {
  present(subscription.state.gateway_subscription_id)
}

/// The gateway customer the subscription is billed to.
pub fn gateway_customer_id(subscription: Subscription) -> Option(String) {
  present(subscription.state.gateway_customer_id)
}

/// A canceled subscription is over: no gateway event brings it back.
pub fn is_terminal(subscription: Subscription) -> Bool {
  subscription.state.status == Canceled
}

/// Whether an event that happened at `occurred_at` is older than the latest
/// one already applied. Events without a time are never stale.
pub fn is_stale(
  subscription: Subscription,
  occurred_at: Option(Timestamp),
) -> Bool {
  case occurred_at, subscription.state.last_event_at {
    Some(at), Some(last) -> timestamp.compare(at, last) == order.Lt
    _, _ -> False
  }
}

/// Remembers when the latest applied event happened.
pub fn record_event(
  subscription: Subscription,
  occurred_at: Option(Timestamp),
) -> Subscription {
  case occurred_at {
    None -> subscription
    Some(_) ->
      Subscription(
        SubscriptionSnapshot(..subscription.state, last_event_at: occurred_at),
      )
  }
}

/// The gateway now bills the subscription for another plan.
pub fn change_plan(subscription: Subscription, plan_id: Int) -> Subscription {
  Subscription(SubscriptionSnapshot(..subscription.state, plan_id:))
}

/// Records a billing period reported late (by an event older than the latest
/// one applied) when it ends after the one already stored. The status is left
/// alone: newer events decided it.
pub fn extend_period(
  subscription: Subscription,
  period_start: Option(Timestamp),
  period_end: Option(Timestamp),
) -> Subscription {
  let state = subscription.state
  let later = case period_end, state.current_period_end {
    Some(new_end), Some(old_end) ->
      timestamp.compare(new_end, old_end) == order.Gt
    Some(_), None -> True
    None, _ -> False
  }
  case later {
    False -> subscription
    True ->
      Subscription(
        SubscriptionSnapshot(
          ..state,
          current_period_start: option.or(
            period_start,
            state.current_period_start,
          ),
          current_period_end: period_end,
        ),
      )
  }
}

/// The checkout completed. The gateway subscription reference is attached when
/// the gateway reports one.
pub fn activate(
  subscription: Subscription,
  gateway_subscription_id: Option(String),
) -> Subscription {
  let state = subscription.state
  Subscription(
    SubscriptionSnapshot(
      ..state,
      status: Active,
      gateway_subscription_id: option.or(
        present(gateway_subscription_id),
        state.gateway_subscription_id,
      ),
    ),
  )
}

/// A paid invoice: the subscription is active for the reported billing period.
pub fn confirm_payment(
  subscription: Subscription,
  period_start: Option(Timestamp),
  period_end: Option(Timestamp),
) -> Subscription {
  let state = subscription.state
  Subscription(
    SubscriptionSnapshot(
      ..state,
      status: Active,
      current_period_start: option.or(period_start, state.current_period_start),
      current_period_end: option.or(period_end, state.current_period_end),
    ),
  )
}

/// A failed payment.
pub fn mark_past_due(subscription: Subscription) -> Subscription {
  Subscription(SubscriptionSnapshot(..subscription.state, status: PastDue))
}

/// Mirrors a subscription update reported by the gateway. `None` means the
/// gateway reported no status (or one with no local meaning).
pub fn sync_from_gateway(
  subscription: Subscription,
  status: Option(SubscriptionStatus),
  cancel_at_period_end: Bool,
) -> Subscription {
  let state = subscription.state
  Subscription(
    SubscriptionSnapshot(
      ..state,
      status: option.unwrap(status, state.status),
      cancel_at_period_end:,
    ),
  )
}

/// Ends the subscription. Canceling twice keeps the first date.
pub fn cancel(subscription: Subscription, now: Timestamp) -> Subscription {
  let state = subscription.state
  Subscription(
    SubscriptionSnapshot(
      ..state,
      status: Canceled,
      canceled_at: option.or(state.canceled_at, Some(now)),
    ),
  )
}

fn present(value: Option(String)) -> Option(String) {
  case value {
    Some("") -> None
    _ -> value
  }
}
