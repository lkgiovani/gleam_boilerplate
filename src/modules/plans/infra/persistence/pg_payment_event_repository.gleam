import gleam/dynamic/decode.{type Decoder}
import gleam/json
import gleam/option.{type Option}
import gleam/time/timestamp.{type Timestamp}
import modules/plans/domain/errors
import modules/plans/domain/payment_event.{type PaymentEvent, PaymentEvent}
import modules/plans/domain/payment_event_repository.{
  type PaymentEventRepository, PaymentEventRepository,
}
import pog
import shared/domain/error.{type AppError}
import shared/infra/persistence/postgres

const entity = "PaymentEvent"

const columns =
  "id, gateway_event_id, gateway_name, event_type, subscription_id, user_id,
  payload::text, processed, processed_at, error, created_at"

pub fn new(db: pog.Connection) -> PaymentEventRepository {
  PaymentEventRepository(
    add_if_absent: add_if_absent(db, _),
    lock_by_gateway_event_id: fn(gateway_name, gateway_event_id) {
      get(db, gateway_name, gateway_event_id, " FOR UPDATE")
    },
    get_by_gateway_event_id: fn(gateway_name, gateway_event_id) {
      get(db, gateway_name, gateway_event_id, "")
    },
    save: save(db, _),
  )
}

/// The unique index on (gateway_name, gateway_event_id) makes a second
/// delivery of the same event a no-op.
fn add_if_absent(
  db: pog.Connection,
  event: PaymentEvent,
) -> Result(Nil, AppError) {
  pog.query(
    "INSERT INTO payment_events (gateway_event_id, gateway_name, event_type, subscription_id,
                                 user_id, payload, processed, processed_at, error, created_at)
     VALUES ($1, $2, $3, $4, $5, $6::text::jsonb, $7, $8, $9, $10)
     ON CONFLICT DO NOTHING",
  )
  |> pog.parameter(pog.text(event.gateway_event_id))
  |> pog.parameter(pog.text(event.gateway_name))
  |> pog.parameter(pog.text(event.event_type))
  |> pog.parameter(pog.nullable(pog.int, event.subscription_id))
  |> pog.parameter(pog.nullable(pog.int, event.user_id))
  |> pog.parameter(pog.text(json_or_empty(event.payload)))
  |> pog.parameter(pog.bool(event.processed))
  |> pog.parameter(pog.nullable(pog.timestamp, event.processed_at))
  |> pog.parameter(pog.nullable(pog.text, event.error))
  |> pog.parameter(pog.timestamp(event.created_at))
  |> pog.execute(db)
  |> postgres.done(entity:)
}

fn get(
  db: pog.Connection,
  gateway_name: String,
  gateway_event_id: String,
  lock: String,
) -> Result(PaymentEvent, AppError) {
  pog.query("SELECT " <> columns <> " FROM payment_events
     WHERE gateway_name = $1 AND gateway_event_id = $2" <> lock)
  |> pog.parameter(pog.text(gateway_name))
  |> pog.parameter(pog.text(gateway_event_id))
  |> pog.returning(row_decoder())
  |> pog.execute(db)
  |> postgres.single(entity:, not_found: errors.payment_event_not_found())
}

fn save(db: pog.Connection, event: PaymentEvent) -> Result(Nil, AppError) {
  pog.query(
    "UPDATE payment_events
        SET gateway_event_id = $2, gateway_name = $3, event_type = $4, subscription_id = $5,
            user_id = $6, payload = $7::text::jsonb, processed = $8, processed_at = $9,
            error = $10
      WHERE id = $1",
  )
  |> pog.parameter(pog.int(event.id))
  |> pog.parameter(pog.text(event.gateway_event_id))
  |> pog.parameter(pog.text(event.gateway_name))
  |> pog.parameter(pog.text(event.event_type))
  |> pog.parameter(pog.nullable(pog.int, event.subscription_id))
  |> pog.parameter(pog.nullable(pog.int, event.user_id))
  |> pog.parameter(pog.text(json_or_empty(event.payload)))
  |> pog.parameter(pog.bool(event.processed))
  |> pog.parameter(pog.nullable(pog.timestamp, event.processed_at))
  |> pog.parameter(pog.nullable(pog.text, event.error))
  |> pog.execute(db)
  |> postgres.affected_one(entity:, not_found: errors.payment_event_not_found())
}

/// The payload column holds JSON: a body that does not parse is stored as `{}`.
fn json_or_empty(raw: String) -> String {
  case json.parse(raw, decode.dynamic) {
    Ok(_) -> raw
    Error(_) -> "{}"
  }
}

fn row_decoder() -> Decoder(PaymentEvent) {
  use id <- decode.field(0, decode.int)
  use gateway_event_id <- decode.field(1, decode.string)
  use gateway_name <- decode.field(2, decode.string)
  use event_type <- decode.field(3, decode.string)
  use subscription_id <- decode.field(4, decode.optional(decode.int))
  use user_id <- decode.field(5, decode.optional(decode.int))
  use payload <- decode.field(6, decode.string)
  use processed <- decode.field(7, decode.bool)
  use processed_at <- decode.field(8, optional_timestamp())
  use error <- decode.field(9, decode.optional(decode.string))
  use created_at <- decode.field(10, pog.timestamp_decoder())
  decode.success(PaymentEvent(
    id:,
    gateway_event_id:,
    gateway_name:,
    event_type:,
    subscription_id:,
    user_id:,
    payload:,
    processed:,
    processed_at:,
    error:,
    created_at:,
  ))
}

fn optional_timestamp() -> Decoder(Option(Timestamp)) {
  decode.optional(pog.timestamp_decoder())
}
