import gleam/json.{type Json}
import gleam/list
import gleam/time/calendar
import gleam/time/timestamp
import modules/health/application/dto.{
  type CheckHealthOutput, type CheckReadinessOutput,
}
import modules/health/domain/readiness.{type HealthStatus}
import shared/domain/error.{type AppError}
import shared/infra/http/response
import wisp.{type Response}

pub type HealthController {
  HealthController(
    check_health: fn(Nil) -> Result(CheckHealthOutput, AppError),
    check_readiness: fn(Nil) -> Result(CheckReadinessOutput, AppError),
  )
}

pub fn check_health(controller: HealthController) -> Response {
  controller.check_health(Nil) |> response.respond(200, present_health)
}

pub fn check_ready(controller: HealthController) -> Response {
  case controller.check_readiness(Nil) {
    Ok(output) ->
      response.json(present_readiness(output), case output.status {
        readiness.Healthy -> 200
        readiness.Unhealthy -> 503
      })
    Error(err) -> response.error(err)
  }
}

fn present_health(output: CheckHealthOutput) -> Json {
  json.object([
    #("status", status(output.status)),
    #(
      "timestamp",
      json.string(timestamp.to_rfc3339(output.timestamp, calendar.utc_offset)),
    ),
    #("uptime", json.float(output.uptime)),
  ])
}

fn present_readiness(output: CheckReadinessOutput) -> Json {
  let components =
    list.map(output.components, fn(component) {
      #(component.0, json.object([#("status", status(component.1))]))
    })
  json.object([
    #("status", status(output.status)),
    #("components", json.object(components)),
  ])
}

fn status(status: HealthStatus) -> Json {
  case status {
    readiness.Healthy -> json.string("healthy")
    readiness.Unhealthy -> json.string("unhealthy")
  }
}
