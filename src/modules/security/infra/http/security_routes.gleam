import gleam/http.{Post}
import modules/security/infra/http/security_controller.{type SecurityController}
import shared/infra/http/auth.{type Authenticator}
import shared/infra/http/response
import wisp.{type Request, type Response}

pub fn handle(
  req: Request,
  segments: List(String),
  controller: SecurityController,
  authenticator: Authenticator,
) -> Response {
  case req.method, segments {
    Post, ["users", id, "unblock"] -> {
      use principal <- auth.require_principal(req, authenticator)
      use <- auth.require_admin(principal)
      security_controller.unblock_user(controller, id, principal)
    }
    _, _ -> response.route_not_found(req)
  }
}
