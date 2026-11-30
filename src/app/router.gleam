import app/container.{type Context}
import gleam/http.{Get}
import modules/auth/infra/http/auth_routes
import modules/health/infra/http/health_controller
import modules/security/infra/http/security_routes
import modules/users/infra/http/user_routes
import shared/infra/http/response
import wisp.{type Request, type Response}

pub fn handle_request(req: Request, ctx: Context) -> Response {
  use <- wisp.log_request(req)
  use <- wisp.rescue_crashes
  use req <- wisp.handle_head(req)

  case req.method, wisp.path_segments(req) {
    Get, ["health"] -> health_controller.check_health(ctx.health)
    Get, ["ready"] -> health_controller.check_ready(ctx.health)
    _, ["auth", ..rest] ->
      auth_routes.handle(req, rest, ctx.auth, ctx.authenticator)
    _, ["api", "users", ..rest] ->
      user_routes.handle(req, rest, ctx.users, ctx.authenticator)
    _, ["api", "security", ..rest] ->
      security_routes.handle(req, rest, ctx.security, ctx.authenticator)
    _, _ -> response.route_not_found(req)
  }
}
