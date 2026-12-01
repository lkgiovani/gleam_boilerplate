import modules/plans/domain/billing_customer.{type BillingCustomer}
import shared/domain/error.{type AppError}

/// Stores the gateway customer of each user.
pub type BillingCustomerRepository {
  BillingCustomerRepository(
    /// (user id, gateway name). NOT_FOUND when the user has no customer at
    /// that gateway yet.
    find: fn(Int, String) -> Result(BillingCustomer, AppError),
    add: fn(BillingCustomer) -> Result(Nil, AppError),
  )
}
