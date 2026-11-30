import gleam/http/request
import gleam/list
import gleam/result
import modules/auth/application/dto.{type AuthenticateInput, AuthenticateInput}
import modules/auth/domain/tokens.{type TokenClaims}
import modules/auth/infra/http/cookies
import shared/domain/error.{type AppError}
import shared/infra/http/auth.{type Authenticator, Principal}
import wisp.{type Request}

pub fn new(
  authenticate: fn(AuthenticateInput) -> Result(TokenClaims, AppError),
) -> Authenticator {
  fn(req) {
    use claims <- result.map(
      authenticate(AuthenticateInput(extract_token(req))),
    )
    Principal(
      user_id: claims.user_id,
      email: claims.email,
      admin: claims.admin,
      token_id: claims.token_id,
      token_expires_at: claims.expires_at,
    )
  }
}

fn extract_token(req: Request) -> String {
  case request.get_header(req, "authorization") {
    Ok("Bearer " <> token) -> token
    _ ->
      request.get_cookies(req)
      |> list.key_find(cookies.access_token)
      |> result.unwrap("")
  }
}
