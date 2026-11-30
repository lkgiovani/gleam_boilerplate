import app/config.{type Config}
import gleam/time/timestamp
import modules/auth/container as auth_module
import modules/auth/infra/http/auth_controller.{type AuthController}
import modules/health/container as health_module
import modules/health/infra/http/health_controller.{type HealthController}
import modules/security/container as security_module
import modules/security/infra/http/security_controller.{type SecurityController}
import modules/users/container as users_module
import modules/users/infra/http/user_controller.{type UserController}
import pog
import shared/infra/http/auth.{type Authenticator}
import valkyrie

pub type Context {
  Context(
    health: HealthController,
    auth: AuthController,
    users: UserController,
    security: SecurityController,
    authenticator: Authenticator,
  )
}

pub fn new(
  config: Config,
  db: pog.Connection,
  redis: valkyrie.Connection,
) -> Context {
  let security = security_module.new(db)
  let users = users_module.new(db)
  let auth =
    auth_module.new(
      config.auth,
      db,
      redis,
      accounts_on: users_module.accounts,
      block_checker: security.block_checker,
      activity_reporter: security.activity_reporter,
    )

  Context(
    health: health_module.new(db, redis, timestamp.system_time()),
    auth: auth.controller,
    users: users.controller,
    security: security.controller,
    authenticator: auth.authenticator,
  )
}
