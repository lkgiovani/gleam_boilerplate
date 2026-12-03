//// Periodic housekeeping: rows that can no longer be used (expired tokens,
//// checkouts nobody finished) are removed instead of piling up forever.

import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/otp/actor
import gleam/otp/supervision.{type ChildSpecification}
import shared/domain/error.{type AppError}
import wisp

/// A named job. It answers how many rows it removed or changed.
pub type Task {
  Task(name: String, run: fn() -> Result(Int, AppError))
}

/// One hour.
pub const default_interval_ms = 3_600_000

/// A worker that runs every task, waits `interval_ms` and starts over. The
/// first round runs right after boot.
pub fn supervised(
  tasks: List(Task),
  interval_ms: Int,
) -> ChildSpecification(Nil) {
  supervision.worker(fn() {
    let pid = process.spawn(fn() { loop(tasks, interval_ms) })
    Ok(actor.Started(pid:, data: Nil))
  })
}

/// Runs every task once. A failing task is logged and does not stop the
/// others.
pub fn run(tasks: List(Task)) -> Nil {
  list.each(tasks, fn(task) {
    case task.run() {
      Ok(0) -> Nil
      Ok(count) ->
        wisp.log_info(
          "cleanup " <> task.name <> " rows=" <> int.to_string(count),
        )
      Error(err) ->
        wisp.log_warning(
          "cleanup " <> task.name <> " failed err=" <> err.message,
        )
    }
  })
}

fn loop(tasks: List(Task), interval_ms: Int) -> Nil {
  run(tasks)
  process.sleep(interval_ms)
  loop(tasks, interval_ms)
}
