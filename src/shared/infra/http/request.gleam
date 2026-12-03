import gleam/dynamic/decode.{type Decoder}
import gleam/http/request
import gleam/int
import gleam/json
import gleam/list
import gleam/option
import gleam/result
import gleam/string
import shared/domain/error.{type AppError}
import shared/infra/http/response
import wisp.{type Request, type Response}

pub fn require_json(
  req: Request,
  decoder: Decoder(a),
  next: fn(a) -> Response,
) -> Response {
  case decode_json(req, decoder) {
    Ok(value) -> next(value)
    Error(err) -> response.error(err)
  }
}

pub fn decode_json(req: Request, decoder: Decoder(a)) -> Result(a, AppError) {
  use _ <- result.try(ensure_json_content_type(req))
  case wisp.read_body_bits(req) {
    Error(Nil) -> Error(error.invalid_argument("Invalid request body"))
    Ok(body) -> parse(body, decoder)
  }
}

/// A body is optional here: without one the `default` is used and no
/// `content-type` is needed.
pub fn require_optional_json(
  req: Request,
  decoder: Decoder(a),
  default: a,
  next: fn(a) -> Response,
) -> Response {
  let decoded = case wisp.read_body_bits(req) {
    Error(Nil) -> Error(error.invalid_argument("Invalid request body"))
    Ok(<<>>) -> Ok(default)
    Ok(body) -> {
      use _ <- result.try(ensure_json_content_type(req))
      parse(body, decode.optional(decoder))
      |> result.map(option.unwrap(_, default))
    }
  }
  case decoded {
    Ok(value) -> next(value)
    Error(err) -> response.error(err)
  }
}

/// JSON endpoints only read `application/json` bodies. Besides being correct,
/// it keeps cross-site HTML forms (which cannot send that type without a CORS
/// preflight) from reaching them.
fn ensure_json_content_type(req: Request) -> Result(Nil, AppError) {
  let media_type =
    request.get_header(req, "content-type")
    |> result.unwrap("")
    |> string.split(";")
    |> list.first
    |> result.unwrap("")
    |> string.trim
    |> string.lowercase
  case media_type {
    "application/json" -> Ok(Nil)
    _ ->
      Error(error.unsupported_media_type(
        "Content-Type must be application/json",
      ))
  }
}

fn parse(body: BitArray, decoder: Decoder(a)) -> Result(a, AppError) {
  case json.parse_bits(body, decoder) {
    Ok(value) -> Ok(value)
    Error(json.UnableToDecode(errors)) ->
      Error(error.validation("Validation failed", list.map(errors, detail)))
    Error(_) -> Error(error.invalid_argument("Body is not valid JSON"))
  }
}

pub const client_ip_header = "x-client-ip"

pub fn client_ip(req: Request) -> String {
  request.get_header(req, client_ip_header) |> result.unwrap("")
}

pub fn header(req: Request, name: String) -> String {
  request.get_header(req, name) |> result.unwrap("")
}

fn detail(err: decode.DecodeError) -> #(String, String) {
  let decode.DecodeError(expected:, found:, path:) = err
  #("/" <> string.join(path, "/"), "expected " <> expected <> ", got " <> found)
}

pub fn positive_int_param(name: String, raw: String) -> Result(Int, AppError) {
  case int.parse(raw) {
    Ok(value) if value > 0 -> Ok(value)
    _ ->
      Error(
        error.validation("Validation failed", [
          #("/" <> name, "must be a positive integer"),
        ]),
      )
  }
}

pub fn require(
  result: Result(a, AppError),
  next: fn(a) -> Response,
) -> Response {
  case result {
    Ok(value) -> next(value)
    Error(err) -> response.error(err)
  }
}
