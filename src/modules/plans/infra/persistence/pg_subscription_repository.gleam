import gleam/dynamic/decode.{type Decoder}
import gleam/list
import gleam/option.{type Option}
import gleam/time/timestamp.{type Timestamp}
import modules/plans/domain/errors
import modules/plans/domain/subscription.{
  type Subscription, type SubscriptionStatus, SubscriptionSnapshot,
}
import modules/plans/domain/subscription_repository.{
  type SubscriptionRepository, SubscriptionRepository,
}
import pog
import shared/domain/error.{type AppError}
import shared/infra/persistence/postgres

const entity = "Subscription"

const columns =
  "id, user_id, plan_id, status, gateway_subscription_id, gateway_customer_id,
  gateway_checkout_session_id, gateway_name, current_period_start, current_period_end,
  cancel_at_period_end, canceled_at, trial_end, last_event_at, created_at, updated_at"

pub fn new(db: pog.Connection) -> SubscriptionRepository {
  repository(db, "")
}

/// The same repository, but every subscription it loads stays locked until
/// the surrounding transaction ends. For the webhook transaction: two events
/// about one subscription are applied one after the other, never interleaved.
pub fn locking(db: pog.Connection) -> SubscriptionRepository {
  repository(db, " FOR UPDATE")
}

fn repository(db: pog.Connection, lock: String) -> SubscriptionRepository {
  let not_found = errors.subscription_not_found()
  let first = fn(db, condition, values, not_found) {
    first(db, condition, values, not_found, lock)
  }
  SubscriptionRepository(
    add: add(db, _),
    save: save(db, _),
    get_by_id: fn(id) { first(db, "id = $1", [pog.int(id)], not_found) },
    get_by_gateway_subscription_id: fn(gateway_name, gateway_subscription_id) {
      first(
        db,
        "gateway_name = $1 AND gateway_subscription_id = $2",
        [pog.text(gateway_name), pog.text(gateway_subscription_id)],
        not_found,
      )
    },
    get_by_checkout_session_id: fn(gateway_name, checkout_session_id) {
      first(
        db,
        "gateway_name = $1 AND gateway_checkout_session_id = $2",
        [pog.text(gateway_name), pog.text(checkout_session_id)],
        not_found,
      )
    },
    get_active_by_user_id: fn(user_id) {
      first(
        db,
        "user_id = $1 AND status = ANY($2)",
        [pog.int(user_id), statuses(subscription.entitled_statuses)],
        errors.active_subscription_not_found(),
      )
    },
    get_open_by_gateway_customer_id: fn(gateway_name, gateway_customer_id) {
      first(
        db,
        "gateway_name = $1 AND gateway_customer_id = $2 AND status = ANY($3)",
        [
          pog.text(gateway_name),
          pog.text(gateway_customer_id),
          statuses(subscription.open_statuses),
        ],
        not_found,
      )
    },
    expire_incomplete_before: fn(before) {
      pog.query(
        "UPDATE subscriptions SET status = $1, updated_at = NOW()
          WHERE status = $2 AND created_at < $3",
      )
      |> pog.parameter(
        pog.text(subscription.status_to_string(subscription.Expired)),
      )
      |> pog.parameter(
        pog.text(subscription.status_to_string(subscription.Incomplete)),
      )
      |> pog.parameter(pog.timestamp(before))
      |> pog.execute(db)
      |> postgres.count(entity:)
    },
  )
}

fn add(
  db: pog.Connection,
  new_subscription: Subscription,
) -> Result(Subscription, AppError) {
  let s = subscription.snapshot(new_subscription)
  let sql = "
    INSERT INTO subscriptions (user_id, plan_id, status, gateway_subscription_id,
                               gateway_customer_id, gateway_checkout_session_id, gateway_name,
                               current_period_start, current_period_end, cancel_at_period_end,
                               canceled_at, trial_end, last_event_at, created_at, updated_at)
    VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $14)
    RETURNING " <> columns

  pog.query(sql)
  |> pog.parameter(pog.int(s.user_id))
  |> pog.parameter(pog.int(s.plan_id))
  |> pog.parameter(pog.text(subscription.status_to_string(s.status)))
  |> pog.parameter(pog.nullable(pog.text, s.gateway_subscription_id))
  |> pog.parameter(pog.nullable(pog.text, s.gateway_customer_id))
  |> pog.parameter(pog.nullable(pog.text, s.checkout_session_id))
  |> pog.parameter(pog.text(s.gateway_name))
  |> pog.parameter(pog.nullable(pog.timestamp, s.current_period_start))
  |> pog.parameter(pog.nullable(pog.timestamp, s.current_period_end))
  |> pog.parameter(pog.bool(s.cancel_at_period_end))
  |> pog.parameter(pog.nullable(pog.timestamp, s.canceled_at))
  |> pog.parameter(pog.nullable(pog.timestamp, s.trial_end))
  |> pog.parameter(pog.nullable(pog.timestamp, s.last_event_at))
  |> pog.parameter(pog.timestamp(s.created_at))
  |> pog.returning(row_decoder())
  |> pog.execute(db)
  |> postgres.single(entity:, not_found: errors.subscription_not_found())
}

fn save(
  db: pog.Connection,
  changed: Subscription,
) -> Result(Subscription, AppError) {
  let s = subscription.snapshot(changed)
  let sql = "
    UPDATE subscriptions
       SET user_id = $2, plan_id = $3, status = $4, gateway_subscription_id = $5,
           gateway_customer_id = $6, gateway_checkout_session_id = $7, gateway_name = $8,
           current_period_start = $9, current_period_end = $10, cancel_at_period_end = $11,
           canceled_at = $12, trial_end = $13, last_event_at = $14, updated_at = $15
     WHERE id = $1
    RETURNING " <> columns

  pog.query(sql)
  |> pog.parameter(pog.int(s.id))
  |> pog.parameter(pog.int(s.user_id))
  |> pog.parameter(pog.int(s.plan_id))
  |> pog.parameter(pog.text(subscription.status_to_string(s.status)))
  |> pog.parameter(pog.nullable(pog.text, s.gateway_subscription_id))
  |> pog.parameter(pog.nullable(pog.text, s.gateway_customer_id))
  |> pog.parameter(pog.nullable(pog.text, s.checkout_session_id))
  |> pog.parameter(pog.text(s.gateway_name))
  |> pog.parameter(pog.nullable(pog.timestamp, s.current_period_start))
  |> pog.parameter(pog.nullable(pog.timestamp, s.current_period_end))
  |> pog.parameter(pog.bool(s.cancel_at_period_end))
  |> pog.parameter(pog.nullable(pog.timestamp, s.canceled_at))
  |> pog.parameter(pog.nullable(pog.timestamp, s.trial_end))
  |> pog.parameter(pog.nullable(pog.timestamp, s.last_event_at))
  |> pog.parameter(pog.timestamp(timestamp.system_time()))
  |> pog.returning(row_decoder())
  |> pog.execute(db)
  |> postgres.single(entity:, not_found: errors.subscription_not_found())
}

fn first(
  db: pog.Connection,
  condition: String,
  values: List(pog.Value),
  not_found: AppError,
  lock: String,
) -> Result(Subscription, AppError) {
  pog.query(
    "SELECT "
    <> columns
    <> " FROM subscriptions WHERE "
    <> condition
    <> " ORDER BY id LIMIT 1"
    <> lock,
  )
  |> list.fold(values, _, pog.parameter)
  |> pog.returning(row_decoder())
  |> pog.execute(db)
  |> postgres.single(entity:, not_found:)
}

fn statuses(values: List(SubscriptionStatus)) -> pog.Value {
  pog.array(
    fn(status) { pog.text(subscription.status_to_string(status)) },
    values,
  )
}

fn row_decoder() -> Decoder(Subscription) {
  use id <- decode.field(0, decode.int)
  use user_id <- decode.field(1, decode.int)
  use plan_id <- decode.field(2, decode.int)
  use status <- decode.field(3, status_decoder())
  use gateway_subscription_id <- decode.field(4, decode.optional(decode.string))
  use gateway_customer_id <- decode.field(5, decode.optional(decode.string))
  use checkout_session_id <- decode.field(6, decode.optional(decode.string))
  use gateway_name <- decode.field(7, decode.string)
  use current_period_start <- decode.field(8, optional_timestamp())
  use current_period_end <- decode.field(9, optional_timestamp())
  use cancel_at_period_end <- decode.field(10, decode.bool)
  use canceled_at <- decode.field(11, optional_timestamp())
  use trial_end <- decode.field(12, optional_timestamp())
  use last_event_at <- decode.field(13, optional_timestamp())
  use created_at <- decode.field(14, pog.timestamp_decoder())
  use updated_at <- decode.field(15, optional_timestamp())
  decode.success(
    subscription.restore(SubscriptionSnapshot(
      id:,
      user_id:,
      plan_id:,
      status:,
      gateway_subscription_id:,
      gateway_customer_id:,
      checkout_session_id:,
      gateway_name:,
      current_period_start:,
      current_period_end:,
      cancel_at_period_end:,
      canceled_at:,
      trial_end:,
      last_event_at:,
      created_at:,
      updated_at:,
    )),
  )
}

fn status_decoder() -> Decoder(SubscriptionStatus) {
  use raw <- decode.then(decode.string)
  case subscription.status_from_string(raw) {
    Ok(status) -> decode.success(status)
    Error(Nil) -> decode.failure(subscription.Incomplete, "SubscriptionStatus")
  }
}

fn optional_timestamp() -> Decoder(Option(Timestamp)) {
  decode.optional(pog.timestamp_decoder())
}
