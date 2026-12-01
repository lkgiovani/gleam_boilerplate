//// The OpenAPI document of the whole API, assembled from the routes each
//// module documents, and the Swagger UI that renders it.

import gleam/http.{Get}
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

/// GET /docs: Swagger UI, loaded from a CDN, pointed at /docs/json.
pub fn ui(title: String) -> Response {
  let title = houdini.escape(title)
  wisp.html_response("<!doctype html>
<html lang=\"en\">
  <head>
    <meta charset=\"utf-8\">
    <meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">
    <title>" <> title <> " - API docs</title>
    <link rel=\"stylesheet\" href=\"https://unpkg.com/swagger-ui-dist@5/swagger-ui.css\">
  </head>
  <body>
    <div id=\"swagger-ui\"></div>
    <script src=\"https://unpkg.com/swagger-ui-dist@5/swagger-ui-bundle.js\" crossorigin></script>
    <script>
      window.onload = () => {
        window.ui = SwaggerUIBundle({ url: \"/docs/json\", dom_id: \"#swagger-ui\" });
      };
    </script>
  </body>
</html>
", 200)
}
