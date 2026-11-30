import gleam/json
import gleam/list
import modules/auth/application/dto.{
  type ChangePasswordInput, type ClientInfo, type ConfirmEmailInput,
  type ForgotPasswordInput, type LoginInput, type LogoutInput,
  type RefreshTokenInput, type RegisterInput, type ResetPasswordInput,
  type SessionOutput, type TokensOutput, ChangePasswordInput, ClientInfo,
  ConfirmEmailInput, ForgotPasswordInput, LoginInput, LogoutInput,
  RefreshTokenInput, RegisterInput, ResetPasswordInput,
}
import modules/auth/infra/http/auth_presenter as presenter
import modules/auth/infra/http/auth_schemas as schemas
import modules/auth/infra/http/cookies.{type SessionCookieConfig}
import shared/domain/error.{type AppError}
import shared/infra/http/auth.{type Principal}
import shared/infra/http/request
import shared/infra/http/response
import wisp.{type Request, type Response}

pub type AuthController {
  AuthController(
    register: fn(RegisterInput) -> Result(SessionOutput, AppError),
    login: fn(LoginInput) -> Result(SessionOutput, AppError),
    refresh_token: fn(RefreshTokenInput) -> Result(TokensOutput, AppError),
    logout: fn(LogoutInput) -> Result(Nil, AppError),
    confirm_email: fn(ConfirmEmailInput) -> Result(Nil, AppError),
    forgot_password: fn(ForgotPasswordInput) -> Result(Nil, AppError),
    reset_password: fn(ResetPasswordInput) -> Result(Nil, AppError),
    change_password: fn(ChangePasswordInput) -> Result(Nil, AppError),
    cookies: SessionCookieConfig,
  )
}

pub fn register(controller: AuthController, req: Request) -> Response {
  use body <- request.require_json(req, schemas.register_body())
  controller.register(RegisterInput(
    name: body.name,
    email: body.email,
    password: body.password,
    client: client_info(req, body.device_id),
  ))
  |> respond_session(controller, req, 201, _)
}

pub fn login(controller: AuthController, req: Request) -> Response {
  use body <- request.require_json(req, schemas.login_body())
  controller.login(LoginInput(
    email: body.email,
    password: body.password,
    client: client_info(req, body.device_id),
  ))
  |> respond_session(controller, req, 200, _)
}

pub fn refresh(controller: AuthController, req: Request) -> Response {
  use body <- request.require_optional_json(
    req,
    schemas.refresh_body(),
    schemas.empty_refresh_body,
  )
  let refresh_token = case body.refresh_token {
    "" -> cookies.refresh_token_cookie(req)
    token -> token
  }

  case
    controller.refresh_token(RefreshTokenInput(
      refresh_token:,
      client: client_info(req, body.device_id),
    ))
  {
    Error(err) -> response.error(err)
    Ok(tokens) ->
      case cookies.is_cookie_mode(req) {
        True ->
          response.json(presenter.message("tokens refreshed"), 200)
          |> cookies.set_auth_cookies(tokens, controller.cookies)
        False ->
          json.object([#("token_pair", presenter.token_pair(tokens))])
          |> response.json(200)
      }
  }
}

pub fn logout(controller: AuthController, principal: Principal) -> Response {
  controller.logout(LogoutInput(
    user_id: principal.user_id,
    token_id: principal.token_id,
    token_expires_at: principal.token_expires_at,
  ))
  |> confirm("logged out successfully")
  |> cookies.clear_auth_cookies
}

pub fn confirm_email(controller: AuthController, req: Request) -> Response {
  use token <- request.require_optional_json(req, schemas.token_body(), "")
  let token = case token {
    "" -> query_token(req)
    token -> token
  }
  controller.confirm_email(ConfirmEmailInput(token:))
  |> confirm("email confirmed")
}

pub fn confirm_email_link(
  controller: AuthController,
  req: Request,
) -> Response {
  controller.confirm_email(ConfirmEmailInput(token: query_token(req)))
  |> confirm("email confirmed")
}

pub fn forgot_password(controller: AuthController, req: Request) -> Response {
  use email <- request.require_json(req, schemas.forgot_password_body())
  controller.forgot_password(ForgotPasswordInput(email:))
  |> confirm("if the email exists, a reset link has been sent")
}

pub fn reset_password(controller: AuthController, req: Request) -> Response {
  use body <- request.require_json(req, schemas.reset_password_body())
  controller.reset_password(ResetPasswordInput(
    token: body.token,
    new_password: body.new_password,
  ))
  |> confirm("password reset")
}

pub fn change_password(
  controller: AuthController,
  req: Request,
  principal: Principal,
) -> Response {
  use body <- request.require_json(req, schemas.change_password_body())
  controller.change_password(ChangePasswordInput(
    user_id: principal.user_id,
    current_password: body.current_password,
    new_password: body.new_password,
  ))
  |> confirm("password changed")
}

fn respond_session(
  controller: AuthController,
  req: Request,
  status: Int,
  result: Result(SessionOutput, AppError),
) -> Response {
  case result {
    Error(err) -> response.error(err)
    Ok(session) -> {
      let user = #("user", presenter.user(session.account))
      case cookies.is_cookie_mode(req) {
        True ->
          response.json(json.object([user]), status)
          |> cookies.set_auth_cookies(session.tokens, controller.cookies)
        False ->
          json.object([
            user,
            #("token_pair", presenter.token_pair(session.tokens)),
          ])
          |> response.json(status)
      }
    }
  }
}

fn confirm(result: Result(Nil, AppError), text: String) -> Response {
  response.respond(result, 200, fn(_) { presenter.message(text) })
}

fn client_info(req: Request, body_device_id: String) -> ClientInfo {
  ClientInfo(
    device_id: case body_device_id {
      "" -> request.header(req, "x-device-id")
      device_id -> device_id
    },
    user_agent: request.header(req, "user-agent"),
    ip_address: request.client_ip(req),
  )
}

fn query_token(req: Request) -> String {
  case list.key_find(wisp.get_query(req), "token") {
    Ok(token) -> token
    Error(Nil) -> ""
  }
}
