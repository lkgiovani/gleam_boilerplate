import gleam/http.{Get, Post, Put}
import modules/users/infra/http/user_controller.{type UserController}
import shared/infra/http/auth.{type Authenticator}
import shared/infra/http/response
import wisp.{type Request, type Response}

pub fn handle(
  req: Request,
  segments: List(String),
  controller: UserController,
  authenticator: Authenticator,
) -> Response {
  case req.method, segments {
    Get, ["me"] -> {
      use principal <- auth.require_principal(req, authenticator)
      user_controller.get_me(controller, principal)
    }
    Put, ["me"] -> {
      use principal <- auth.require_principal(req, authenticator)
      user_controller.update_me(controller, req, principal)
    }

    Post, [] -> {
      use principal <- auth.require_principal(req, authenticator)
      use <- auth.require_admin(principal)
      user_controller.create(controller, req)
    }
    Get, [id] -> {
      use principal <- auth.require_principal(req, authenticator)
      use <- auth.require_admin(principal)
      user_controller.get_by_id(controller, id)
    }

    _, _ -> response.route_not_found(req)
  }
}
