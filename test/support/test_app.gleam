import app/container.{type Context, Context}
import app/docs
import app/rate_limit
import app/router
import gleam/dynamic/decode
import gleam/json
import gleam/list
import gleam/time/timestamp
import modules/auth/application/unit_of_work.{Stores}
import modules/auth/container as auth_module
import modules/auth/domain/refresh_token.{type RefreshToken}
import modules/auth/domain/tokens.{TokenIdentity}
import modules/auth/infra/http/cookies.{SessionCookieConfig}
import modules/auth/infra/providers/jwt_token_provider.{
  type JwtConfig, JwtConfig,
}
import modules/health/container as health_module
import modules/health/domain/probes.{Probes}
import modules/payments/infra/mock/mock_payment_gateway.{type Mock}
import modules/plans/application/usecases/handle_webhook
import modules/plans/container as plans_module
import modules/security/container as security_module
import modules/security/domain/policy
import modules/users/container as users_module
import modules/users/domain/user.{type User, UserSnapshot}
import modules/users/domain/user_repository.{type UserRepository}
import modules/users/infra/providers/pbkdf2_password_hasher
import shared/domain/error.{type AppError}
import support/auth_fakes.{type SentEmail, VerificationTables}
import support/in_memory_plans.{type PlansTables}
import support/in_memory_security_repository.{type SecurityTables}
import support/in_memory_user_repository
import support/table.{type Table}
import wisp.{type Request, type Response}
import wisp/simulate

pub fn jwt() -> JwtConfig {
  JwtConfig(
    access_secret: "test-access-secret-with-at-least-32-chars",
    refresh_secret: "test-refresh-secret-with-at-least-32-chars",
    access_expiry_minutes: 15,
    refresh_expiry_days: 7,
    issuer: "saas-boilerplate",
  )
}

pub type TestApp {
  TestApp(
    ctx: Context,
    users: UserRepository,
    refresh_tokens: Table(RefreshToken),
    outbox: Table(SentEmail),
    security: SecurityTables,
    plans: PlansTables,
    /// The payment gateway, impersonating "stripe" (programmable).
    gateway: Mock,
  )
}

pub fn new() -> TestApp {
  new_with_dependencies(up: True)
}

pub fn new_with_dependencies(up up: Bool) -> TestApp {
  let user_rows = table.new()
  let users_repo = in_memory_user_repository.new(user_rows)
  let users = users_module.build(users_repo, pbkdf2_password_hasher.new(1000))

  let refresh_rows = table.new()
  let verification_tables =
    VerificationTables(email: table.new(), reset: table.new())
  let outbox = table.new()
  let security_tables = in_memory_security_repository.tables()
  let security =
    security_module.build(
      in_memory_security_repository.new(security_tables),
      policy.default(),
      fn(_) { Nil },
    )

  let checkpoints = fn() {
    [
      table.checkpoint(user_rows),
      table.checkpoint(refresh_rows),
      table.checkpoint(verification_tables.email),
      table.checkpoint(verification_tables.reset),
    ]
  }
  let stores =
    Stores(
      accounts: users.accounts,
      refresh_tokens: auth_fakes.refresh_token_repository(refresh_rows),
      verifications: auth_fakes.verification_token_repository(
        verification_tables,
      ),
    )
  let auth =
    auth_module.build(
      auth_module.Ports(
        accounts: users.accounts,
        block_checker: security.block_checker,
        activity_reporter: security.activity_reporter,
        tokens: jwt_token_provider.new(jwt()),
        blacklist: auth_fakes.token_blacklist(table.new()),
        mailer: auth_fakes.mailer(outbox),
        refresh_tokens: stores.refresh_tokens,
        verifications: stores.verifications,
        cookies: SessionCookieConfig(
          access_max_age_seconds: 900,
          refresh_max_age_seconds: 604_800,
        ),
        log_warning: fn(_) { Nil },
      ),
      auth_module.Transactions(
        register: in_memory(stores, checkpoints),
        refresh_token: in_memory(stores, checkpoints),
        confirm_email: in_memory(stores, checkpoints),
        reset_password: in_memory(stores, checkpoints),
      ),
    )

  let plans_tables = in_memory_plans.tables()
  let gateway = mock_payment_gateway.start("stripe")
  let plans =
    plans_module.build(
      plans_module.Ports(
        plans: in_memory_plans.plan_repository(plans_tables),
        subscriptions: in_memory_plans.subscription_repository(plans_tables),
        events: in_memory_plans.payment_event_repository(plans_tables),
        customers: in_memory_plans.billing_customer_repository(plans_tables),
        accounts: users.accounts,
        gateway: mock_payment_gateway.billing(gateway),
        parser: mock_payment_gateway.webhooks(gateway),
        log_info: fn(_) { Nil },
        log_warning: fn(_) { Nil },
      ),
      in_memory(
        handle_webhook.Stores(
          subscriptions: in_memory_plans.subscription_repository(plans_tables),
          events: in_memory_plans.payment_event_repository(plans_tables),
        ),
        fn() { in_memory_plans.checkpoints(plans_tables) },
      ),
    )

  TestApp(
    users: users_repo,
    refresh_tokens: refresh_rows,
    outbox:,
    security: security_tables,
    plans: plans_tables,
    gateway:,
    ctx: Context(
      health: health_module.build(
        Probes(database: fn() { up }, cache: fn() { up }),
        timestamp.system_time(),
      ),
      auth: auth.controller,
      users: users.controller,
      security: security.controller,
      plans: plans.controller,
      webhooks: plans.webhooks,
      authenticator: auth.authenticator,
      feature_gate: plans.feature_gate,
      rate_limiter: rate_limit.new(max: 100, window_ms: 60_000),
      routes: docs.routes(),
      service_name: "test-service",
      version: "0.1.0",
    ),
  )
}

/// A transaction over the in-memory tables: `Error` restores them.
fn in_memory(
  stores: stores,
  checkpoints: fn() -> List(fn() -> Nil),
) -> fn(fn(stores) -> Result(a, AppError)) -> Result(a, AppError) {
  fn(work) {
    let rollbacks = checkpoints()
    case work(stores) {
      Ok(value) -> Ok(value)
      Error(err) -> {
        list.each(rollbacks, fn(rollback) { rollback() })
        Error(err)
      }
    }
  }
}

pub fn send(app: TestApp, req: Request) -> Response {
  router.handle_request(req, app.ctx)
}

pub fn seed_user(
  app: TestApp,
  name: String,
  email: String,
  admin: Bool,
) -> User {
  let assert Ok(new_user) = user.create(name, email)
  let assert Ok(stored) =
    app.users.add(user.restore(UserSnapshot(..user.snapshot(new_user), admin:)))
  stored
}

pub fn token_for(u: User) -> String {
  let s = user.snapshot(u)
  jwt_token_provider.new(jwt()).issue(TokenIdentity(
    user_id: s.id,
    email: s.email,
    admin: s.admin,
    email_verified: s.email_verified,
  )).access_token
}

pub fn as_user(req: Request, u: User) -> Request {
  bearer(req, token_for(u))
}

pub fn bearer(req: Request, token: String) -> Request {
  simulate.header(req, "authorization", "Bearer " <> token)
}

pub fn field(response: Response, name: String) -> String {
  at(response, [name])
}

pub fn at(response: Response, path: List(String)) -> String {
  let assert Ok(value) =
    json.parse(simulate.read_body(response), decode.at(path, decode.string))
  value
}
