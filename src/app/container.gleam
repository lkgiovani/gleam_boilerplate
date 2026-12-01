import app/config.{type Config}
import app/docs
import app/rate_limit.{type RateLimiter}
import gleam/time/timestamp
import modules/auth/container as auth_module
import modules/auth/infra/http/auth_controller.{type AuthController}
import modules/health/container as health_module
import modules/health/infra/http/health_controller.{type HealthController}
import modules/payments/container as payments_module
import modules/plans/container as plans_module
import modules/plans/infra/http/feature_gate.{type FeatureGate}
import modules/plans/infra/http/plans_controller.{type PlansController}
import modules/plans/infra/http/webhook_controller.{type WebhookController}
import modules/security/container as security_module
import modules/security/infra/http/security_controller.{type SecurityController}
import modules/users/container as users_module
import modules/users/infra/http/user_controller.{type UserController}
import pog
import shared/infra/http/auth.{type Authenticator}
import shared/infra/http/openapi.{type Route}
import valkyrie

pub type Context {
  Context(
    health: HealthController,
    auth: AuthController,
    users: UserController,
    security: SecurityController,
    plans: PlansController,
    webhooks: WebhookController,
    authenticator: Authenticator,
    /// For the app's own routes: `feature_gate.require_feature`.
    feature_gate: FeatureGate,
    rate_limiter: RateLimiter,
    /// The documented routes: the OpenAPI document and the `http.route` of
    /// spans and metrics.
    routes: List(Route),
    service_name: String,
    version: String,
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
  let gateway = payments_module.new(config.payments)
  let plans =
    plans_module.new(
      db,
      users_module.accounts(db),
      gateway.billing,
      gateway.webhooks,
    )

  Context(
    health: health_module.new(db, redis, timestamp.system_time()),
    auth: auth.controller,
    users: users.controller,
    security: security.controller,
    plans: plans.controller,
    webhooks: plans.webhooks,
    authenticator: auth.authenticator,
    feature_gate: plans.feature_gate,
    rate_limiter: rate_limit.new(max: 100, window_ms: 60_000),
    routes: docs.routes(),
    service_name: config.service_name,
    version: config.version,
  )
}
