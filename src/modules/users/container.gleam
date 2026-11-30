import modules/users/application/services/account_service
import modules/users/application/usecases/create_user
import modules/users/application/usecases/get_me
import modules/users/application/usecases/get_user
import modules/users/application/usecases/update_me
import modules/users/contract/accounts.{type Accounts}
import modules/users/domain/password_hasher.{type PasswordHasher}
import modules/users/domain/user_repository.{type UserRepository}
import modules/users/infra/http/user_controller.{
  type UserController, UserController,
}
import modules/users/infra/persistence/pg_user_repository
import modules/users/infra/providers/pbkdf2_password_hasher
import pog
import shared/infra/observability/instrument.{instrument}

pub type UsersModule {
  UsersModule(controller: UserController, accounts: Accounts)
}

pub fn new(db: pog.Connection) -> UsersModule {
  build(pg_user_repository.new(db), hasher())
}

pub fn accounts(db: pog.Connection) -> Accounts {
  account_service.new(pg_user_repository.new(db), hasher())
}

fn hasher() -> PasswordHasher {
  pbkdf2_password_hasher.new(pbkdf2_password_hasher.default_iterations)
}

pub fn build(users: UserRepository, hasher: PasswordHasher) -> UsersModule {
  UsersModule(
    accounts: account_service.new(users, hasher),
    controller: UserController(
      create_user: instrument("users.create_user", create_user.execute(users, _)),
      get_user: instrument("users.get_user", get_user.execute(users, _)),
      get_me: instrument("users.get_me", get_me.execute(users, _)),
      update_me: instrument("users.update_me", update_me.execute(users, _)),
    ),
  )
}
