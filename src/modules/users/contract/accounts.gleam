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
    /// The session generation: access tokens issued for an older one are no
    /// longer valid.
    token_version: Int,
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
    /// (email, password). Fails the same way, and after the same work, whether
    /// the email is unknown or the password is wrong.
    authenticate: fn(String, String) -> Result(Account, AppError),
    get: fn(Int) -> Result(Account, AppError),
    get_by_email: fn(String) -> Result(Account, AppError),
    confirm_email: fn(Int) -> Result(Nil, AppError),
    /// (id, current, new). Ends every session of the user.
    change_password: fn(Int, String, String) -> Result(Nil, AppError),
    /// (id, new). Ends every session of the user.
    reset_password: fn(Int, String) -> Result(Nil, AppError),
    record_access: fn(Int, Timestamp) -> Result(Nil, AppError),
    /// Ends every session of the user: access tokens issued so far stop being
    /// accepted.
    revoke_sessions: fn(Int) -> Result(Nil, AppError),
  )
}
