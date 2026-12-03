import gleam/http.{Get, Post, Put}
import gleam/json.{type Json}
import gleam/list
import shared/infra/http/openapi.{type Route}

const tag = "Auth"

const cookie_mode_note =
  "Send `X-Auth-Mode: cookie` to receive the tokens in httpOnly cookies instead of the body."

pub fn routes() -> List(Route) {
  let token_body = openapi.object([], [#("token", openapi.string())])
  let single_use_errors = [400, 404, 409, 410, 415, 429]

  [
    openapi.route(
      Post,
      "/auth/register",
      "Register a local account and email its confirmation link",
      tag,
    )
      |> openapi.describe(
        "With REQUIRE_EMAIL_VERIFICATION (the default) the answer is only a message, the same whether the email was free or taken: the account signs in after confirming the address. Without it the first session is opened at once and a taken email is a 409. "
        <> cookie_mode_note,
      )
      |> openapi.body(fields(["name", "email", "password", "device_id"]))
      |> openapi.response(201, registration())
      |> openapi.errors([400, 409, 415, 422, 429]),
    openapi.route(
      Post,
      "/auth/login",
      "Sign in: returns an access token and a refresh token",
      tag,
    )
      |> openapi.describe(cookie_mode_note)
      |> openapi.body(fields(["email", "password", "device_id"]))
      |> openapi.response(200, session())
      |> openapi.errors([400, 401, 403, 415, 422, 429]),
    openapi.route(
      Post,
      "/auth/refresh",
      "Exchange a refresh token for a new pair (rotation with theft detection)",
      tag,
    )
      |> openapi.describe(
        "The token comes from the body or from the `refresh_token` cookie. A token that came in the cookie is always answered in cookies, never in the body.",
      )
      |> openapi.body(fields(["refresh_token", "device_id"]))
      |> openapi.response(
        200,
        openapi.object([], [
          #("token_pair", token_pair()),
          #("message", openapi.string()),
        ]),
      )
      |> openapi.errors([400, 401, 403, 415, 429]),
    openapi.route(
      Post,
      "/auth/confirm-email",
      "Confirm the account email with the emailed token",
      tag,
    )
      |> openapi.body(token_body)
      |> openapi.response(200, openapi.message())
      |> openapi.errors(single_use_errors),
    openapi.route(
      Get,
      "/auth/confirm-email",
      "The page the emailed confirmation link opens (HTML)",
      tag,
    )
      |> openapi.describe(
        "It changes nothing: the page submits the token of the link (`#token=`) with POST /auth/confirm-email.",
      ),
    openapi.route(
      Post,
      "/auth/resend-verification",
      "Email a new confirmation link (always 200, even for unknown emails)",
      tag,
    )
      |> openapi.body(fields(["email"]))
      |> openapi.response(200, openapi.message())
      |> openapi.errors([400, 415, 429]),
    openapi.route(
      Post,
      "/auth/forgot-password",
      "Email a password reset link (always 200, even for unknown emails)",
      tag,
    )
      |> openapi.body(fields(["email"]))
      |> openapi.response(200, openapi.message())
      |> openapi.errors([400, 415, 429]),
    openapi.route(
      Get,
      "/auth/reset-password",
      "The page the emailed reset link opens (HTML)",
      tag,
    )
      |> openapi.describe(
        "It changes nothing: the page submits the token of the link (`#token=`) and the new password with POST /auth/reset-password.",
      ),
    openapi.route(
      Post,
      "/auth/reset-password",
      "Set a new password with the emailed reset token",
      tag,
    )
      |> openapi.body(fields(["token", "new_password"]))
      |> openapi.response(200, openapi.message())
      |> openapi.errors(single_use_errors),
    openapi.route(
      Post,
      "/auth/logout",
      "End every session of the user (access and refresh tokens)",
      tag,
    )
      |> openapi.secured
      |> openapi.response(200, openapi.message())
      |> openapi.errors([401]),
    openapi.route(
      Put,
      "/auth/change-password",
      "Change the password of the authenticated user",
      tag,
    )
      |> openapi.describe(
        "Every session of the user ends, the calling one included: sign in again with the new password.",
      )
      |> openapi.secured
      |> openapi.body(fields(["current_password", "new_password"]))
      |> openapi.response(200, openapi.message())
      |> openapi.errors([400, 401, 412, 415]),
  ]
}

/// Missing fields read as "", so the use case answers with its own 400.
fn fields(names: List(String)) -> Json {
  openapi.object([], list.map(names, fn(name) { #(name, openapi.string()) }))
}

/// Same shape as GET /api/users/me.
fn profile() -> Json {
  openapi.object(
    [
      #("id", openapi.integer()),
      #("name", openapi.string()),
      #("email", openapi.string()),
      #("img_url", openapi.nullable(openapi.string())),
      #("admin", openapi.boolean()),
      #("active", openapi.boolean()),
      #("email_verified", openapi.boolean()),
      #("source", openapi.string()),
      #("created_at", openapi.date_time()),
    ],
    [
      #("metadata", openapi.any()),
      #("last_access", openapi.date_time()),
      #("updated_at", openapi.date_time()),
    ],
  )
}

fn token_pair() -> Json {
  openapi.object(
    [
      #("access_token", openapi.string()),
      #("refresh_token", openapi.string()),
      #("expires_in", openapi.integer()),
    ],
    [],
  )
}

/// In cookie mode the tokens go in httpOnly cookies and `token_pair` is
/// omitted.
fn session() -> Json {
  openapi.object([#("user", profile())], [#("token_pair", token_pair())])
}

/// A session, or only a message while the email awaits confirmation.
fn registration() -> Json {
  openapi.object([], [
    #("user", profile()),
    #("token_pair", token_pair()),
    #("message", openapi.string()),
  ])
}
