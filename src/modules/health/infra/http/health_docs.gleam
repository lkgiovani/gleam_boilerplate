import gleam/http.{Get}
import shared/infra/http/openapi.{type Route}

pub fn routes() -> List(Route) {
  let status = openapi.one_of(["healthy", "unhealthy"])
  let readiness =
    openapi.object(
      [
        #("status", status),
        #("components", openapi.map(openapi.object([#("status", status)], []))),
      ],
      [],
    )
  [
    openapi.route(Get, "/health", "Liveness check", "Health")
      |> openapi.describe("Returns 200 while the process is up.")
      |> openapi.response(
        200,
        openapi.object(
          [
            #("status", status),
            #("timestamp", openapi.date_time()),
            #("uptime", openapi.number()),
          ],
          [],
        ),
      ),
    openapi.route(Get, "/ready", "Readiness check", "Health")
      |> openapi.describe(
        "Checks the database and the cache. Returns 503 when any of them is unhealthy.",
      )
      |> openapi.response(200, readiness)
      |> openapi.response(503, readiness),
  ]
}
