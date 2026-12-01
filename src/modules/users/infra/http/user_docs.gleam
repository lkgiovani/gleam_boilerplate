import gleam/http.{Get, Post, Put}
import gleam/json.{type Json}
import shared/infra/http/openapi.{type Route}

const tag = "Users"

pub fn routes() -> List(Route) {
  let summary =
    openapi.object(
      [
        #("id", openapi.integer()),
        #("name", openapi.string()),
        #("email", openapi.string()),
      ],
      [],
    )
  [
    openapi.route(
      Get,
      "/api/users/me",
      "Profile of the authenticated user",
      tag,
    )
      |> openapi.secured
      |> openapi.response(200, profile())
      |> openapi.errors([401, 404]),
    openapi.route(
      Put,
      "/api/users/me",
      "Update the authenticated user profile",
      tag,
    )
      |> openapi.secured
      |> openapi.body(
        openapi.object([], [
          #("name", openapi.string()),
          #("img_url", openapi.string()),
        ]),
      )
      |> openapi.response(200, profile())
      |> openapi.errors([400, 401, 422]),
    openapi.route(
      Post,
      "/api/users",
      "Create a user without credentials (admin)",
      tag,
    )
      |> openapi.secured
      |> openapi.body(
        openapi.object([], [
          #("name", openapi.string()),
          #("email", openapi.string()),
        ]),
      )
      |> openapi.response(201, summary)
      |> openapi.errors([400, 401, 403, 409]),
    openapi.route(Get, "/api/users/{id}", "Find a user by id (admin)", tag)
      |> openapi.secured
      |> openapi.path_param("id", openapi.positive_integer())
      |> openapi.response(200, summary)
      |> openapi.errors([401, 403, 404, 422]),
  ]
}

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
