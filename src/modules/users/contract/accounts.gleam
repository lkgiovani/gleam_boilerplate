import gleam/option.{type Option}
import gleam/time/timestamp.{type Timestamp}
import shared/domain/error.{type AppError}

pub type Account {
  Account(
    id: Int,
    name: String,
    email: String,
    img_url: Option(String),
    admin: Bool,
    active: Bool,
    email_verified: Bool,
    source: String,
    metadata: Option(String),
    last_access: Option(Timestamp),
    created_at: Timestamp,
    updated_at: Option(Timestamp),
  )
}

pub type RegisterAccountInput {
  RegisterAccountInput(name: String, email: String, password: String)
}

pub type Accounts {
  Accounts(
    register: fn(RegisterAccountInput) -> Result(Account, AppError),
    authenticate: fn(String, String) -> Result(Account, AppError),
    get: fn(Int) -> Result(Account, AppError),
    get_by_email: fn(String) -> Result(Account, AppError),
    confirm_email: fn(Int) -> Result(Nil, AppError),
    change_password: fn(Int, String, String) -> Result(Nil, AppError),
    reset_password: fn(Int, String) -> Result(Nil, AppError),
    record_access: fn(Int, Timestamp) -> Result(Nil, AppError),
  )
}
