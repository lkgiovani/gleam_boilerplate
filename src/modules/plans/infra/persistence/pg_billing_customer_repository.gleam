import gleam/dynamic/decode.{type Decoder}
import modules/plans/domain/billing_customer.{
  type BillingCustomer, BillingCustomer,
}
import modules/plans/domain/billing_customer_repository.{
  type BillingCustomerRepository, BillingCustomerRepository,
}
import modules/plans/domain/errors
import pog
import shared/domain/error.{type AppError}
import shared/infra/persistence/postgres

const entity = "BillingCustomer"

pub fn new(db: pog.Connection) -> BillingCustomerRepository {
  BillingCustomerRepository(
    find: fn(user_id, gateway_name) { find(db, user_id, gateway_name) },
    add: add(db, _),
  )
}

fn find(
  db: pog.Connection,
  user_id: Int,
  gateway_name: String,
) -> Result(BillingCustomer, AppError) {
  pog.query(
    "SELECT user_id, gateway_name, gateway_customer_id FROM billing_customers
     WHERE user_id = $1 AND gateway_name = $2",
  )
  |> pog.parameter(pog.int(user_id))
  |> pog.parameter(pog.text(gateway_name))
  |> pog.returning(row_decoder())
  |> pog.execute(db)
  |> postgres.single(entity:, not_found: errors.billing_customer_not_found())
}

fn add(db: pog.Connection, customer: BillingCustomer) -> Result(Nil, AppError) {
  pog.query(
    "INSERT INTO billing_customers (user_id, gateway_name, gateway_customer_id)
     VALUES ($1, $2, $3)",
  )
  |> pog.parameter(pog.int(customer.user_id))
  |> pog.parameter(pog.text(customer.gateway_name))
  |> pog.parameter(pog.text(customer.gateway_customer_id))
  |> pog.execute(db)
  |> postgres.done(entity:)
}

fn row_decoder() -> Decoder(BillingCustomer) {
  use user_id <- decode.field(0, decode.int)
  use gateway_name <- decode.field(1, decode.string)
  use gateway_customer_id <- decode.field(2, decode.string)
  decode.success(BillingCustomer(user_id:, gateway_name:, gateway_customer_id:))
}
