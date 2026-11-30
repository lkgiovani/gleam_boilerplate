import gleam/http.{Get, Post, Put}
import modules/auth/infra/http/auth_controller.{type AuthController}
import shared/infra/http/auth.{type Authenticator}
import shared/infra/http/response
import wisp.{type Request, type Response}

pub fn handle(
  req: Request,
  segments: List(String),
  controller: AuthController,
  authenticator: Authenticator,
) -> Response {
  case req.method, segments {
    Post, ["register"] -> auth_controller.register(controller, req)
    Post, ["login"] -> auth_controller.login(controller, req)
    Post, ["refresh"] -> auth_controller.refresh(controller, req)
    Post, ["confirm-email"] -> auth_controller.confirm_email(controller, req)
    Get, ["confirm-email"] ->
      auth_controller.confirm_email_link(controller, req)
    Post, ["forgot-password"] ->
      auth_controller.forgot_password(controller, req)
    Post, ["reset-password"] -> auth_controller.reset_password(controller, req)

    Post, ["logout"] -> {
      use principal <- auth.require_principal(req, authenticator)
      auth_controller.logout(controller, principal)
    }
    Put, ["change-password"] -> {
      use principal <- auth.require_principal(req, authenticator)
      auth_controller.change_password(controller, req, principal)
    }

    _, _ -> response.route_not_found(req)
  }
}
