//// The OpenAPI document of the whole API, assembled from the routes each
//// module documents, and the Swagger UI that renders it. Both are served only
//// when DOCS_ENABLED says so (off by default in production).

import gleam/bit_array
import gleam/crypto
import gleam/http.{Get}
import gleam/http/response
import gleam/json
import gleam/list
import houdini
import modules/auth/infra/http/auth_docs
import modules/health/infra/http/health_docs
import modules/plans/infra/http/plans_docs
import modules/security/infra/http/security_docs
import modules/users/infra/http/user_docs
import shared/infra/http/openapi.{type Route}
import wisp.{type Response}

/// Swagger UI comes from a CDN, pinned to one exact version. The integrity
/// hashes make the browser refuse the files if the CDN ever serves anything
/// else. To upgrade: change the version and recompute both hashes
/// (`curl -s <url> | openssl dgst -sha384 -binary | openssl base64 -A`).
const swagger_ui = "https://unpkg.com/swagger-ui-dist@5.36.0"

const swagger_css_integrity =
  "sha384-z/AtSaOHGn5MJ5auAHXUypohywlIWLBZo1jeGmhdpVIbCnFhxAH92cwdV41oyINc"

const swagger_bundle_integrity =
  "sha384-fUpRgC19yPykTqzdrUbdAg8NTiu16NEKf9U12J+IJWCg8/1mEI8f2+PEIz60Wyd+"

const init_script =
  "window.addEventListener(\"load\", () => {
        window.ui = SwaggerUIBundle({ url: \"/docs/json\", dom_id: \"#swagger-ui\" });
      });"

pub fn routes() -> List(Route) {
  list.flatten([
    health_docs.routes(),
    auth_docs.routes(),
    user_docs.routes(),
    security_docs.routes(),
    plans_docs.routes(),
    own_routes(),
  ])
}

fn own_routes() -> List(Route) {
  [
    openapi.route(Get, "/docs", "This documentation (Swagger UI)", "Docs"),
    openapi.route(Get, "/docs/json", "The OpenAPI document", "Docs")
      |> openapi.response(200, openapi.any()),
  ]
}

/// GET /docs/json
pub fn document(title: String, version: String) -> Response {
  openapi.document(title, version, routes())
  |> json.to_string
  |> wisp.json_response(200)
}

/// GET /docs: Swagger UI pointed at /docs/json. The page may load only the
/// pinned Swagger UI files and its own start-up script, and call this origin.
pub fn ui(title: String) -> Response {
  let title = houdini.escape(title)
  let script_hash =
    crypto.hash(crypto.Sha256, <<init_script:utf8>>)
    |> bit_array.base64_encode(True)
  wisp.html_response("<!doctype html>
<html lang=\"en\">
  <head>
    <meta charset=\"utf-8\">
    <meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">
    <title>" <> title <> " - API docs</title>
    <link rel=\"stylesheet\" href=\"" <> swagger_ui <> "/swagger-ui.css\" integrity=\"" <> swagger_css_integrity <> "\" crossorigin=\"anonymous\">
  </head>
  <body>
    <div id=\"swagger-ui\"></div>
    <script src=\"" <> swagger_ui <> "/swagger-ui-bundle.js\" integrity=\"" <> swagger_bundle_integrity <> "\" crossorigin=\"anonymous\"></script>
    <script>" <> init_script <> "</script>
  </body>
</html>
", 200)
  |> response.set_header(
    "content-security-policy",
    "default-src 'none'; script-src "
      <> swagger_ui
      <> "/ 'sha256-"
      <> script_hash
      <> "'; style-src "
      <> swagger_ui
      <> "/ 'unsafe-inline'; img-src 'self' data:; font-src data:; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
  )
}
