//// The global per-IP rate limit: every client address gets a request budget
//// per window (100 per minute by default), counted in memory. Every response
//// says how much is left; past the limit the answer is 429. The stricter
//// limits of the auth routes live with those routes.

import gleam/http/response
import gleam/int
import shared/infra/http/rate_limiter.{type Limit, type RateLimiter, Limit}
import shared/infra/http/request
import wisp.{type Request, type Response}

pub opaque type GlobalLimit {
  GlobalLimit(limiter: RateLimiter, limit: Limit)
}

pub fn new(max max: Int, window_ms window_ms: Int) -> GlobalLimit {
  GlobalLimit(limiter: rate_limiter.new(), limit: Limit(max:, window_ms:))
}

pub fn limit(
  req: Request,
  global: GlobalLimit,
  next: fn() -> Response,
) -> Response {
  let outcome =
    rate_limiter.hit(global.limiter, request.client_ip(req), global.limit)
  let response = case outcome.allowed {
    True -> next()
    False -> rate_limiter.too_many_requests(global.limit, outcome)
  }
  response
  |> response.set_header("x-ratelimit-limit", int.to_string(global.limit.max))
  |> response.set_header(
    "x-ratelimit-remaining",
    int.to_string(outcome.remaining),
  )
  |> response.set_header(
    "x-ratelimit-reset",
    int.to_string(outcome.reset_seconds),
  )
}
