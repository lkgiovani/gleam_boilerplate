import gleam/time/timestamp.{type Timestamp}
import shared/domain/error.{type AppError}
import shared/infra/http/response
import wisp.{type Request, type Response}

pub type Principal {
  Principal(
    user_id: Int,
    email: String,
    admin: Bool,
    token_id: String,
    token_expires_at: Timestamp,
  )
}

pub type Authenticator =
  fn(Request) -> Result(Principal, AppError)

pub fn require_principal(
  req: Request,
  authenticator: Authenticator,
  next: fn(Principal) -> Response,
) -> Response {
  case authenticator(req) {
    Ok(principal) -> next(principal)
    Error(err) -> response.error(err)
  }
}

pub fn require_admin(principal: Principal, next: fn() -> Response) -> Response {
  case principal.admin {
    True -> next()
    False -> response.error(error.permission_denied("admin access required"))
  }
}
