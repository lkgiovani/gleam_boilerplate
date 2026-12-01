//// Per-IP rate limit, as the TypeScript service configures it: 100 requests
//// per minute per client address, counted in memory (ETS, one table per
//// app). Every response says how much is left; past the limit the answer is
//// 429.

import gleam/http/response
import gleam/int
import shared/domain/error
import shared/infra/http/request
import shared/infra/http/response as http_response
import wisp.{type Request, type Response}

pub opaque type RateLimiter {
  RateLimiter(table: Table, max: Int, window_ms: Int)
}

type Table

pub fn new(max max: Int, window_ms window_ms: Int) -> RateLimiter {
  RateLimiter(table: new_table(), max:, window_ms:)
}

pub fn limit(
  req: Request,
  limiter: RateLimiter,
  next: fn() -> Response,
) -> Response {
  let #(count, reset_ms) =
    hit(limiter.table, request.client_ip(req), limiter.window_ms)
  let reset_seconds = { reset_ms + 999 } / 1000
  let response = case count > limiter.max {
    False -> next()
    True ->
      error.resource_exhausted(
        "Rate limit exceeded, retry in " <> describe(limiter.window_ms),
      )
      |> http_response.error
      |> response.set_header("retry-after", int.to_string(reset_seconds))
  }
  response
  |> response.set_header("x-ratelimit-limit", int.to_string(limiter.max))
  |> response.set_header(
    "x-ratelimit-remaining",
    int.to_string(int.max(limiter.max - count, 0)),
  )
  |> response.set_header("x-ratelimit-reset", int.to_string(reset_seconds))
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
fn hit(table: Table, key: String, window_ms: Int) -> #(Int, Int)
