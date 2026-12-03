import gleam/option.{Some}
import gleam/result
import gleam/time/timestamp
import modules/users/application/services/account_service
import modules/users/contract/accounts.{type Accounts, RegisterAccountInput}
import modules/users/domain/password_hasher.{type PasswordHasher, PasswordHasher}
import modules/users/domain/user
import modules/users/infra/providers/pbkdf2_password_hasher
import shared/domain/error
import support/in_memory_user_repository
import support/table

fn new_accounts() -> Accounts {
  account_service.new(
    in_memory_user_repository.new(table.new()),
    pbkdf2_password_hasher.new(1000),
  )
}

fn register(accounts: Accounts) -> accounts.Account {
  let assert Ok(account) =
    accounts.register(RegisterAccountInput(
      name: "Ana",
      email: "ana@example.com",
      password: "s3cret-password",
    ))
  account
}

pub fn register_and_authenticate_test() {
  let accounts = new_accounts()
  let account = register(accounts)

  assert account.id == 1
  let assert Ok(signed_in) =
    accounts.authenticate("ana@example.com", "s3cret-password")
  assert signed_in.id == account.id
}

pub fn register_validates_the_input_test() {
  let accounts = new_accounts()

  let assert Error(err) =
    accounts.register(RegisterAccountInput("Ana", "ana@example.com", "short"))
  assert err.message == "Password must be at least 8 characters"

  let assert Error(err) =
    accounts.register(RegisterAccountInput("", "ana@example.com", "long-enough"))
  assert err.message == "Name, email and password are required"
}

pub fn register_rejects_a_taken_email_test() {
  let accounts = new_accounts()
  let _ = register(accounts)

  let assert Error(err) =
    accounts.register(RegisterAccountInput(
      "Ana 2",
      "ana@example.com",
      "long-enough",
    ))
  assert err.code == error.Conflict
}

pub fn wrong_password_and_unknown_email_look_the_same_test() {
  let accounts = new_accounts()
  let _ = register(accounts)

  let assert Error(wrong_password) =
    accounts.authenticate("ana@example.com", "wrong-password")
  let assert Error(unknown_email) =
    accounts.authenticate("nobody@example.com", "s3cret-password")

  assert wrong_password.message == "invalid credentials"
  assert unknown_email == wrong_password
}

pub fn change_password_checks_the_current_one_test() {
  let accounts = new_accounts()
  let account = register(accounts)

  let assert Error(err) =
    accounts.change_password(account.id, "wrong-password", "new-password")
  assert err.message == "Current password is incorrect"

  let assert Ok(Nil) =
    accounts.change_password(account.id, "s3cret-password", "new-password")
  let assert Ok(_) = accounts.authenticate("ana@example.com", "new-password")
  let assert Error(_) =
    accounts.authenticate("ana@example.com", "s3cret-password")
}

pub fn confirm_email_and_record_access_test() {
  let accounts = new_accounts()
  let account = register(accounts)
  let now = timestamp.system_time()

  let assert Ok(Nil) = accounts.confirm_email(account.id)
  let assert Ok(Nil) = accounts.record_access(account.id, now)

  let assert Ok(account) = accounts.get(account.id)
  assert account.email_verified
  assert account.last_access == Some(now)
}

/// A hasher that counts how many passwords it derived.
fn counting_hasher(count: table.Table(Int)) -> PasswordHasher {
  let real = pbkdf2_password_hasher.new(1000)
  PasswordHasher(
    hash: fn(plain) {
      table.put(count, "n", result.unwrap(table.get(count, "n"), 0) + 1)
      real.hash(plain)
    },
    matches: real.matches,
  )
}

pub fn an_unknown_email_costs_a_password_derivation_too_test() {
  let count = table.new()
  let accounts =
    account_service.new(
      in_memory_user_repository.new(table.new()),
      counting_hasher(count),
    )
  let assert Error(_) =
    accounts.authenticate("nobody@example.com", "whatever-pw")
  assert table.get(count, "n") == Ok(1)
}

pub fn a_stale_copy_does_not_undo_a_concurrent_change_test() {
  let rows = table.new()
  let users = in_memory_user_repository.new(rows)
  let accounts = account_service.new(users, pbkdf2_password_hasher.new(1000))
  let account = register(accounts)
  let assert Ok(stale) = users.get_by_id(account.id)

  // A password change lands while another request holds the old copy.
  let assert Ok(Nil) =
    accounts.change_password(
      account.id,
      "s3cret-password",
      "brand-new-password",
    )
  let assert Ok(_) =
    users.save(stale, user.record_access(stale, timestamp.system_time()))

  let assert Ok(_) =
    accounts.authenticate("ana@example.com", "brand-new-password")
  let assert Ok(after) = accounts.get(account.id)
  assert after.token_version == account.token_version + 1
}
