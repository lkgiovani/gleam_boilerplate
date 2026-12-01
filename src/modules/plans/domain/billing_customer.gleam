/// Links a user to the customer record a payment gateway keeps for them. It is
/// reused across checkouts, so a user never ends up with duplicate customers at
/// the same gateway.
pub type BillingCustomer {
  BillingCustomer(
    user_id: Int,
    gateway_name: String,
    gateway_customer_id: String,
  )
}
