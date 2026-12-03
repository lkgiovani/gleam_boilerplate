//// A minimal client of the Stripe REST API: form-encoded requests
//// authenticated with the secret key, JSON responses.

import gleam/bool
import gleam/dynamic/decode.{type Decoder}
import gleam/http.{type Method}
import gleam/http/request
import gleam/httpc
import gleam/int
import gleam/json
import gleam/list
import gleam/result
import gleam/string
import gleam/uri

const host = "api.stripe.com"

const timeout_ms = 30_000

pub fn post(
  secret_key: String,
  path: String,
  form: List(#(String, String)),
  decoder: Decoder(a),
) -> Result(a, String) {
  send(secret_key, http.Post, path, form, [], decoder)
}

/// A POST that creates something. Stripe performs a request with a key it
/// already saw (in the last 24 hours) only once and answers the repeat with
/// the first result.
pub fn post_idempotent(
  secret_key: String,
  path: String,
  form: List(#(String, String)),
  idempotency_key: String,
  decoder: Decoder(a),
) -> Result(a, String) {
  send(
    secret_key,
    http.Post,
    path,
    form,
    [#("idempotency-key", idempotency_key)],
    decoder,
  )
}

pub fn get(
  secret_key: String,
  path: String,
  decoder: Decoder(a),
) -> Result(a, String) {
  send(secret_key, http.Get, path, [], [], decoder)
}

pub fn delete(
  secret_key: String,
  path: String,
  decoder: Decoder(a),
) -> Result(a, String) {
  send(secret_key, http.Delete, path, [], [], decoder)
}

/// A path segment taken from an id (`/v1/subscriptions/<id>`).
pub fn segment(id: String) -> String {
  uri.percent_encode(id)
}

fn send(
  secret_key: String,
  method: Method,
  path: String,
  form: List(#(String, String)),
  headers: List(#(String, String)),
  decoder: Decoder(a),
) -> Result(a, String) {
  // Boot refuses an empty key; this only guards direct use.
  use <- bool.guard(
    secret_key == "",
    Error("stripe: STRIPE_SECRET_KEY is not configured"),
  )

  let req =
    request.new()
    |> request.set_method(method)
    |> request.set_host(host)
    |> request.set_path(path)
    |> request.set_header("authorization", "Bearer " <> secret_key)
    |> request.set_header("content-type", "application/x-www-form-urlencoded")
    |> request.set_body(uri.query_to_string(form))
    |> list.fold(headers, _, fn(req, header) {
      request.set_header(req, header.0, header.1)
    })

  use response <- result.try(
    httpc.configure()
    |> httpc.timeout(timeout_ms)
    |> httpc.dispatch(req)
    |> result.map_error(fn(err) {
      "stripe: request failed: " <> string.inspect(err)
    }),
  )
  case response.status >= 200 && response.status < 300 {
    True ->
      json.parse(response.body, decoder)
      |> result.replace_error("stripe: unexpected response to " <> path)
    False ->
      Error(
        "stripe: "
        <> error_message(response.body)
        <> " (status "
        <> int.to_string(response.status)
        <> ")",
      )
  }
}

/// Stripe errors come as `{"error": {"message": "..."}}`.
fn error_message(body: String) -> String {
  json.parse(body, decode.at(["error", "message"], decode.string))
  |> result.unwrap("request rejected")
}
