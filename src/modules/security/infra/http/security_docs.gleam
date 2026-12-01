import gleam/http.{Post}
import shared/infra/http/openapi.{type Route}

pub fn routes() -> List(Route) {
  [
    openapi.route(
      Post,
      "/api/security/users/{id}/unblock",
      "Lift the active security block of a user (admin)",
      "Security",
    )
    |> openapi.secured
    |> openapi.path_param("id", openapi.positive_integer())
    |> openapi.response(200, openapi.message())
    |> openapi.errors([401, 403, 404, 422]),
  ]
}
