import gleam/erlang/process
import gleam/json
import gleam/string
import gleam/time/duration
import gleam/time/timestamp
import modules/auth/application/dto.{
  type ChangePasswordInput, type ClientInfo, type ConfirmEmailInput,
  type ForgotPasswordInput, type LoginInput, type LogoutInput,
  type RefreshTokenInput, type RegisterInput, type RegisterOutput,
  type ResendVerificationInput, type ResetPasswordInput, type SessionOutput,
  type TokensOutput, ChangePasswordInput, ClientInfo, ConfirmEmailInput,
  ForgotPasswordInput, LoginInput, LogoutInput, RefreshTokenInput, RegisterInput,
  ResendVerificationInput, ResetPasswordInput, SessionOpened,
  VerificationPending,
}
import modules/auth/domain/tokens
import modules/auth/infra/http/auth_presenter as presenter
import modules/auth/infra/http/auth_schemas as schemas
import modules/auth/infra/http/cookies.{type SessionCookieConfig}
import shared/domain/error.{type AppError}
import shared/infra/http/auth.{type Principal}
import shared/infra/http/rate_limiter.{type Limit, type RateLimiter}
import shared/infra/http/request
import shared/infra/http/response
import wisp.{type Request, type Response}

/// The limits of the routes anyone can call without a session. They are much
/// stricter than the global one: these routes check passwords and tokens and
/// send email.
pub type AuthLimits {
  AuthLimits(
    limiter: RateLimiter,
    /// Per client address, on each route.
    per_ip: Limit,
    /// Per account (the email in the request), on each route that names one:
    /// it holds whatever address the attempts come from.
    per_account: Limit,
  )
}

pub type AuthController {
  AuthController(
    register: fn(RegisterInput) -> Result(RegisterOutput, AppError),
    login: fn(LoginInput) -> Result(SessionOutput, AppError),
    refresh_token: fn(RefreshTokenInput) -> Result(TokensOutput, AppError),
    logout: fn(LogoutInput) -> Result(Nil, AppError),
    confirm_email: fn(ConfirmEmailInput) -> Result(Nil, AppError),
    forgot_password: fn(ForgotPasswordInput) -> Result(Nil, AppError),
    resend_verification: fn(ResendVerificationInput) -> Result(Nil, AppError),
    reset_password: fn(ResetPasswordInput) -> Result(Nil, AppError),
    change_password: fn(ChangePasswordInput) -> Result(Nil, AppError),
    cookies: SessionCookieConfig,
    limits: AuthLimits,
    /// The least time (milliseconds) the answers that must not reveal whether
    /// an account exists take: what is left of it is slept.
    uniform_response_ms: Int,
  )
}

pub fn register(controller: AuthController, req: Request) -> Response {
  use <- limit_ip(controller, req, "register")
  use body <- request.require_json(req, schemas.register_body())
  use <- limit_account(controller, "register", body.email)
  use <- at_least(controller.uniform_response_ms)
  let registered =
    controller.register(RegisterInput(
      name: body.name,
      email: body.email,
      password: body.password,
      client: client_info(req, body.device_id),
    ))
  case registered {
    Error(err) -> response.error(err)
    Ok(SessionOpened(session)) -> respond_session(controller, req, 201, session)
    Ok(VerificationPending) ->
      presenter.message(
        "registration received: confirm the email address to sign in",
      )
      |> response.json(201)
  }
}

pub fn login(controller: AuthController, req: Request) -> Response {
  use <- limit_ip(controller, req, "login")
  use body <- request.require_json(req, schemas.login_body())
  use <- limit_account(controller, "login", body.email)
  let signed_in =
    controller.login(LoginInput(
      email: body.email,
      password: body.password,
      client: client_info(req, body.device_id),
    ))
  case signed_in {
    Error(err) -> response.error(err)
    Ok(session) -> respond_session(controller, req, 200, session)
  }
}

pub fn refresh(controller: AuthController, req: Request) -> Response {
  use <- limit_ip(controller, req, "refresh")
  use body <- request.require_optional_json(
    req,
    schemas.refresh_body(),
    schemas.empty_refresh_body,
  )

  // A token that arrived in the httpOnly cookie is answered in cookies only,
  // whatever the mode header says: otherwise a script could trade the cookie
  // it cannot read for tokens it can.
  let #(refresh_token, from_cookie) = case body.refresh_token {
    "" -> #(cookies.refresh_token_cookie(req), True)
    token -> #(token, False)
  }

  case
    controller.refresh_token(RefreshTokenInput(
      refresh_token:,
      client: client_info(req, body.device_id),
    ))
  {
    Error(err) -> response.error(err)
    Ok(tokens) ->
      case from_cookie || cookies.is_cookie_mode(req) {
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
  use <- limit_ip(controller, req, "confirm-email")
  use token <- request.require_json(req, schemas.token_body())
  controller.confirm_email(ConfirmEmailInput(token:))
  |> confirm("email confirmed")
}

pub fn forgot_password(controller: AuthController, req: Request) -> Response {
  use <- limit_ip(controller, req, "forgot-password")
  use email <- request.require_json(req, schemas.forgot_password_body())
  use <- limit_account(controller, "forgot-password", email)
  use <- at_least(controller.uniform_response_ms)
  controller.forgot_password(ForgotPasswordInput(email:))
  |> confirm("if the email exists, a reset link has been sent")
}

pub fn resend_verification(
  controller: AuthController,
  req: Request,
) -> Response {
  use <- limit_ip(controller, req, "resend-verification")
  use email <- request.require_json(req, schemas.forgot_password_body())
  use <- limit_account(controller, "resend-verification", email)
  use <- at_least(controller.uniform_response_ms)
  controller.resend_verification(ResendVerificationInput(email:))
  |> confirm(
    "if the account exists and is not confirmed, a confirmation link has been sent",
  )
}

pub fn reset_password(controller: AuthController, req: Request) -> Response {
  use <- limit_ip(controller, req, "reset-password")
  use body <- request.require_json(req, schemas.reset_password_body())
  controller.reset_password(ResetPasswordInput(
    token: body.token,
    new_password: body.new_password,
  ))
  |> confirm("password reset")
}

/// Every session of the user ends with the old password, the calling one
/// included: the client signs in again.
pub fn change_password(
  controller: AuthController,
  req: Request,
  principal: Principal,
) -> Response {
  use body <- request.require_json(req, schemas.change_password_body())
  let changed =
    controller.change_password(ChangePasswordInput(
      user_id: principal.user_id,
      current_password: body.current_password,
      new_password: body.new_password,
    ))
  case changed {
    Error(err) -> response.error(err)
    Ok(Nil) ->
      presenter.message("password changed")
      |> response.json(200)
      |> cookies.clear_auth_cookies
  }
}

fn respond_session(
  controller: AuthController,
  req: Request,
  status: Int,
  session: SessionOutput,
) -> Response {
  let user = #("user", presenter.user(session.account))
  case cookies.is_cookie_mode(req) {
    True ->
      response.json(json.object([user]), status)
      |> cookies.set_auth_cookies(session.tokens, controller.cookies)
    False ->
      json.object([user, #("token_pair", presenter.token_pair(session.tokens))])
      |> response.json(status)
  }
}

fn confirm(result: Result(Nil, AppError), text: String) -> Response {
  response.respond(result, 200, fn(_) { presenter.message(text) })
}

fn limit_ip(
  controller: AuthController,
  req: Request,
  route: String,
  next: fn() -> Response,
) -> Response {
  rate_limiter.guard(
    controller.limits.limiter,
    route <> ":ip:" <> request.client_ip(req),
    controller.limits.per_ip,
    next,
  )
}

/// The key is a hash of the normalized email: whatever is sent, a row of the
/// limiter has a fixed size.
fn limit_account(
  controller: AuthController,
  route: String,
  email: String,
  next: fn() -> Response,
) -> Response {
  let account = email |> string.trim |> string.lowercase |> tokens.hash_token
  rate_limiter.guard(
    controller.limits.limiter,
    route <> ":account:" <> account,
    controller.limits.per_account,
    next,
  )
}

/// Makes the answer take at least `min_ms`, so the work done for an existing
/// account (a token stored, an email queued) does not show in the timing.
fn at_least(min_ms: Int, respond: fn() -> Response) -> Response {
  let start = timestamp.system_time()
  let response = respond()
  let elapsed =
    timestamp.difference(start, timestamp.system_time())
    |> duration.to_milliseconds
  case min_ms - elapsed {
    remaining if remaining > 0 -> process.sleep(remaining)
    _ -> Nil
  }
  response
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
