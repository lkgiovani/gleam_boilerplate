import gleam/int
import gleam/time/duration
import gleam/time/timestamp
import shared/domain/error.{type AppError, AppError}
import shared/infra/observability/tracing
import wisp

/// Decorates a use case with what the application layer must not know about:
/// a span named after the use case, the error recorded on it, and one outcome
/// log line. Applied in each module's container.
///
/// Expected business rejections are logged here at warning. Unexpected
/// (reportable) failures are left to the HTTP boundary (`response.error`), so
/// each error is logged exactly once.
pub fn instrument(
  name: String,
  use_case: fn(i) -> Result(o, AppError),
) -> fn(i) -> Result(o, AppError) {
  fn(input) {
    use <- tracing.with_span(name, tracing.Internal, [])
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
      Error(AppError(code:, message:, reportable:, ..)) -> {
        tracing.set_error(error.code_name(code), message)
        case reportable {
          True -> Nil
          False ->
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
        }
      }
    }

    result
  }
}
