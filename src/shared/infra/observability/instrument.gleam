import gleam/int
import gleam/time/duration
import gleam/time/timestamp
import shared/domain/error.{type AppError, AppError}
import wisp

pub fn instrument(
  name: String,
  use_case: fn(i) -> Result(o, AppError),
) -> fn(i) -> Result(o, AppError) {
  fn(input) {
    let start = timestamp.system_time()
    let result = use_case(input)
    let elapsed =
      timestamp.difference(start, timestamp.system_time())
      |> duration.to_milliseconds
      |> int.to_string

    case result {
      Ok(_) ->
        wisp.log_debug(
          "use case completed usecase=" <> name <> " duration_ms=" <> elapsed,
        )
      Error(AppError(reportable: False, code:, message:, ..)) ->
        wisp.log_warning(
          "use case rejected usecase="
          <> name
          <> " duration_ms="
          <> elapsed
          <> " code="
          <> error.code_name(code)
          <> " reason=\""
          <> message
          <> "\"",
        )
      Error(_) -> Nil
    }

    result
  }
}
