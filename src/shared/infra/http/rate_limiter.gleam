//// Fixed-window request counters kept in memory (ETS, one table per limiter).
//// A key is whatever the caller wants to limit: a client address, an account,
//// a route. The window of a key starts at its first request.

import gleam/http/response
import gleam/int
import shared/domain/error
import shared/infra/http/response as http_response
import wisp.{type Response}

pub opaque type RateLimiter {
  RateLimiter(table: Table)
}

type Table

/// How many requests a key may make per window.
pub type Limit {
  Limit(max: Int, window_ms: Int)
}

/// The state of a key after counting one request.
pub type Outcome {
  Outcome(allowed: Bool, remaining: Int, reset_seconds: Int)
}

pub fn new() -> RateLimiter {
  RateLimiter(table: new_table())
}

/// Counts one request of `key` against `limit`.
pub fn hit(limiter: RateLimiter, key: String, limit: Limit) -> Outcome {
  let #(count, reset_ms) = hit_ffi(limiter.table, key, limit.window_ms)
  Outcome(
    allowed: count <= limit.max,
    remaining: int.max(limit.max - count, 0),
    reset_seconds: { reset_ms + 999 } / 1000,
  )
}

/// Runs `next` unless `key` is past `limit`; then the answer is 429 with
/// `retry-after`.
pub fn guard(
  limiter: RateLimiter,
  key: String,
  limit: Limit,
  next: fn() -> Response,
) -> Response {
  let outcome = hit(limiter, key, limit)
  case outcome.allowed {
    True -> next()
    False -> too_many_requests(limit, outcome)
  }
}

pub fn too_many_requests(limit: Limit, outcome: Outcome) -> Response {
  error.resource_exhausted(
    "Rate limit exceeded, retry in " <> describe(limit.window_ms),
  )
  |> http_response.error
  |> response.set_header("retry-after", int.to_string(outcome.reset_seconds))
}

fn describe(window_ms: Int) -> String {
  case window_ms % 60_000, window_ms / 60_000 {
    0, 1 -> "1 minute"
    0, minutes -> int.to_string(minutes) <> " minutes"
    _, _ -> int.to_string(window_ms / 1000) <> " seconds"
  }
}

@external(erlang, "rate_limit_ffi", "new")
fn new_table() -> Table

@external(erlang, "rate_limit_ffi", "hit")
fn hit_ffi(table: Table, key: String, window_ms: Int) -> #(Int, Int)
