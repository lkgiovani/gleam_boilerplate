import modules/auth/application/dto.{type SessionOutput}
import modules/auth/application/unit_of_work.{type UnitOfWork, Stores}
import modules/auth/application/usecases/authenticate
import modules/auth/application/usecases/change_password
import modules/auth/application/usecases/confirm_email
import modules/auth/application/usecases/forgot_password
import modules/auth/application/usecases/login
import modules/auth/application/usecases/logout
import modules/auth/application/usecases/refresh_token
import modules/auth/application/usecases/register
import modules/auth/application/usecases/reset_password
import modules/auth/domain/refresh_token_repository.{type RefreshTokenRepository}
import modules/auth/domain/token_blacklist.{type TokenBlacklist}
import modules/auth/domain/token_provider.{type TokenProvider}
import modules/auth/domain/verification_mailer.{type VerificationMailer}
import modules/auth/domain/verification_token_repository.{
  type VerificationTokenRepository,
}
import modules/auth/infra/http/auth_controller.{
  type AuthController, AuthController,
}
import modules/auth/infra/http/auth_middleware
import modules/auth/infra/http/cookies.{SessionCookieConfig}
import modules/auth/infra/persistence/pg_refresh_token_repository
import modules/auth/infra/persistence/pg_verification_token_repository
import modules/auth/infra/providers/jwt_token_provider.{type JwtConfig}
import modules/auth/infra/providers/redis_token_blacklist
import modules/auth/infra/providers/smtp_verification_mailer.{type SmtpConfig}
import modules/security/contract/security.{
  type ActivityReporter, type BlockChecker,
}
import modules/users/contract/accounts.{type Accounts}
import pog
import shared/infra/http/auth.{type Authenticator}
import shared/infra/observability/instrument.{instrument}
import shared/infra/persistence/postgres
import valkyrie
import wisp

pub type AuthModule {
  AuthModule(controller: AuthController, authenticator: Authenticator)
}

pub type Config {
  Config(jwt: JwtConfig, smtp: SmtpConfig)
}

pub type Ports {
  Ports(
    accounts: Accounts,
    block_checker: BlockChecker,
    activity_reporter: ActivityReporter,
    tokens: TokenProvider,
    blacklist: TokenBlacklist,
    mailer: VerificationMailer,
    refresh_tokens: RefreshTokenRepository,
    verifications: VerificationTokenRepository,
    cookies: cookies.SessionCookieConfig,
    log_warning: fn(String) -> Nil,
  )
}

pub type Transactions {
  Transactions(
    register: UnitOfWork(SessionOutput),
    refresh_token: UnitOfWork(refresh_token.Exchange),
    confirm_email: UnitOfWork(Nil),
    reset_password: UnitOfWork(Nil),
  )
}

pub fn new(
  config: Config,
  db: pog.Connection,
  redis: valkyrie.Connection,
  accounts_on accounts_on: fn(pog.Connection) -> Accounts,
  block_checker block_checker: BlockChecker,
  activity_reporter activity_reporter: ActivityReporter,
) -> AuthModule {
  let stores_on = fn(conn) {
    Stores(
      accounts: accounts_on(conn),
      refresh_tokens: pg_refresh_token_repository.new(conn),
      verifications: pg_verification_token_repository.new(conn),
    )
  }

  build(
    Ports(
      accounts: accounts_on(db),
      block_checker:,
      activity_reporter:,
      tokens: jwt_token_provider.new(config.jwt),
      blacklist: redis_token_blacklist.new(redis),
      mailer: smtp_verification_mailer.new(config.smtp),
      refresh_tokens: pg_refresh_token_repository.new(db),
      verifications: pg_verification_token_repository.new(db),
      cookies: SessionCookieConfig(
        access_max_age_seconds: config.jwt.access_expiry_minutes * 60,
        refresh_max_age_seconds: config.jwt.refresh_expiry_days * 24 * 60 * 60,
      ),
      log_warning: wisp.log_warning,
    ),
    Transactions(
      register: postgres.transaction(db, stores_on),
      refresh_token: postgres.transaction(db, stores_on),
      confirm_email: postgres.transaction(db, stores_on),
      reset_password: postgres.transaction(db, stores_on),
    ),
  )
}

pub fn build(ports: Ports, tx: Transactions) -> AuthModule {
  let authenticate =
    authenticate.Deps(
      tokens: ports.tokens,
      blacklist: ports.blacklist,
      blocks: ports.block_checker,
    )
  let register =
    register.Deps(
      in_tx: tx.register,
      tokens: ports.tokens,
      mailer: ports.mailer,
      log_warning: ports.log_warning,
    )
  let login =
    login.Deps(
      accounts: ports.accounts,
      blocks: ports.block_checker,
      tokens: ports.tokens,
      refresh_tokens: ports.refresh_tokens,
      log_warning: ports.log_warning,
    )
  let refresh =
    refresh_token.Deps(
      in_tx: tx.refresh_token,
      accounts: ports.accounts,
      blocks: ports.block_checker,
      reporter: ports.activity_reporter,
      tokens: ports.tokens,
      log_warning: ports.log_warning,
    )
  let logout =
    logout.Deps(
      blacklist: ports.blacklist,
      refresh_tokens: ports.refresh_tokens,
    )
  let forgot =
    forgot_password.Deps(
      accounts: ports.accounts,
      verifications: ports.verifications,
      mailer: ports.mailer,
    )

  AuthModule(
    authenticator: auth_middleware.new(
      instrument("auth.authenticate", authenticate.execute(authenticate, _)),
    ),
    controller: AuthController(
      register: instrument("auth.register", register.execute(register, _)),
      login: instrument("auth.login", login.execute(login, _)),
      refresh_token: instrument("auth.refresh_token", refresh_token.execute(
        refresh,
        _,
      )),
      logout: instrument("auth.logout", logout.execute(logout, _)),
      confirm_email: instrument("auth.confirm_email", confirm_email.execute(
        tx.confirm_email,
        _,
      )),
      forgot_password: instrument(
        "auth.forgot_password",
        forgot_password.execute(forgot, _),
      ),
      reset_password: instrument("auth.reset_password", reset_password.execute(
        tx.reset_password,
        _,
      )),
      change_password: instrument(
        "auth.change_password",
        change_password.execute(ports.accounts, _),
      ),
      cookies: ports.cookies,
    ),
  )
}
