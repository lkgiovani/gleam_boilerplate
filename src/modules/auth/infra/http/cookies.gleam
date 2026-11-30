import gleam/http/cookie
import gleam/http/request
import gleam/http/response
import gleam/list
import gleam/option.{Some}
import gleam/result
import modules/auth/application/dto.{type TokensOutput}
import wisp.{type Request, type Response}

pub const access_token = "access_token"

pub const refresh_token = "refresh_token"

const refresh_path = "/auth/refresh"

pub type SessionCookieConfig {
  SessionCookieConfig(access_max_age_seconds: Int, refresh_max_age_seconds: Int)
}

pub fn is_cookie_mode(req: Request) -> Bool {
  request.get_header(req, "x-auth-mode") == Ok("cookie")
}

pub fn set_auth_cookies(
  resp: Response,
  tokens: TokensOutput,
  config: SessionCookieConfig,
) -> Response {
  resp
  |> response.set_cookie(
    access_token,
    tokens.access_token,
    attributes("/", config.access_max_age_seconds),
  )
  |> response.set_cookie(
    refresh_token,
    tokens.refresh_token,
    attributes(refresh_path, config.refresh_max_age_seconds),
  )
}

pub fn clear_auth_cookies(resp: Response) -> Response {
  resp
  |> response.expire_cookie(access_token, attributes("/", 0))
  |> response.expire_cookie(refresh_token, attributes(refresh_path, 0))
}

pub fn refresh_token_cookie(req: Request) -> String {
  request.get_cookies(req) |> list.key_find(refresh_token) |> result.unwrap("")
}

fn attributes(path: String, max_age: Int) -> cookie.Attributes {
  cookie.Attributes(
    max_age: Some(max_age),
    domain: option.None,
    path: Some(path),
    secure: True,
    http_only: True,
    same_site: Some(cookie.Lax),
  )
}
