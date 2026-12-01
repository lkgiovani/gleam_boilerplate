import app/container.{type Context}
import app/cors
import app/docs
import app/http_telemetry
import app/rate_limit
import gleam/http.{Get}
import modules/auth/infra/http/auth_routes
import modules/health/infra/http/health_controller
import modules/plans/infra/http/plans_routes
import modules/security/infra/http/security_routes
import modules/users/infra/http/user_routes
import shared/infra/http/response
import wisp.{type Request, type Response}

pub fn handle_request(req: Request, ctx: Context) -> Response {
  use <- http_telemetry.observe(req, ctx.routes)
  use <- wisp.log_request(req)
  use <- wisp.rescue_crashes
  use req <- wisp.handle_head(req)
  use <- cors.handle(req)
  use <- rate_limit.limit(req, ctx.rate_limiter)

  case req.method, wisp.path_segments(req) {
    Get, ["docs"] -> docs.ui(ctx.service_name)
    Get, ["docs", "json"] -> docs.document(ctx.service_name, ctx.version)
    Get, ["health"] -> health_controller.check_health(ctx.health)
    Get, ["ready"] -> health_controller.check_ready(ctx.health)
    _, ["auth", ..rest] ->
      auth_routes.handle(req, rest, ctx.auth, ctx.authenticator)
    _, ["api", "users", ..rest] ->
      user_routes.handle(req, rest, ctx.users, ctx.authenticator)
    _, ["api", "security", ..rest] ->
      security_routes.handle(req, rest, ctx.security, ctx.authenticator)
    _, ["api", "plans", ..rest] ->
      plans_routes.handle_plans(req, rest, ctx.plans, ctx.authenticator)
    _, ["api", "subscriptions", ..rest] ->
      plans_routes.handle_subscriptions(req, rest, ctx.plans, ctx.authenticator)
    _, ["api", "webhooks", ..rest] ->
      plans_routes.handle_webhooks(req, rest, ctx.webhooks)
    _, _ -> response.route_not_found(req)
  }
}
