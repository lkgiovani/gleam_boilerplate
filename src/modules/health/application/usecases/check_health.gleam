import gleam/time/duration
import gleam/time/timestamp.{type Timestamp}
import modules/health/application/dto.{type CheckHealthOutput, CheckHealthOutput}
import modules/health/domain/readiness
import shared/domain/error.{type AppError}

pub fn execute(
  started_at: Timestamp,
  _input: Nil,
) -> Result(CheckHealthOutput, AppError) {
  let now = timestamp.system_time()
  Ok(CheckHealthOutput(
    status: readiness.Healthy,
    timestamp: now,
    uptime: timestamp.difference(started_at, now) |> duration.to_seconds,
  ))
}
