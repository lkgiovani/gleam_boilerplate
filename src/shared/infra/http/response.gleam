import gleam/http
import gleam/json.{type Json}
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import shared/domain/error.{type AppError, type ErrorCode}
import wisp.{type Request, type Response}

pub fn json(body: Json, status: Int) -> Response {
  body |> json.to_string |> wisp.json_response(status)
}

pub fn respond(
  result: Result(a, AppError),
  status: Int,
  present: fn(a) -> Json,
) -> Response {
  case result {
    Ok(value) -> json(present(value), status)
    Error(err) -> error(err)
  }
}

pub fn error(err: AppError) -> Response {
  case err.reportable {
    True ->
      wisp.log_error(
        err.message
        <> " code="
        <> error.code_name(err.code)
        <> case err.cause {
          Some(cause) -> " cause=" <> cause
          None -> ""
        },
      )
    False -> Nil
  }

  let #(status, reason) = http_mapping(err.code)
  let fields = [
    #("status", json.int(status)),
    #("error", json.string(reason)),
    #("message", json.string(err.message)),
  ]
  let fields = case err.code, err.details {
    error.Validation, [_, ..] -> {
      let details =
        list.map(err.details, fn(detail) { #(detail.0, json.string(detail.1)) })
      list.append(fields, [#("details", json.object(details))])
    }
    _, _ -> fields
  }

  json(json.object(fields), status)
}

pub fn route_not_found(req: Request) -> Response {
  let method = req.method |> http.method_to_string |> string.uppercase
  error.not_found("Route " <> method <> ":" <> req.path <> " not found")
  |> error
}

fn http_mapping(code: ErrorCode) -> #(Int, String) {
  case code {
    error.InvalidArgument -> #(400, "Bad Request")
    error.Unauthenticated -> #(401, "Unauthorized")
    error.PermissionDenied -> #(403, "Forbidden")
    error.NotFound -> #(404, "Not Found")
    error.Conflict -> #(409, "Conflict")
    error.Expired -> #(410, "Gone")
    error.FailedPrecondition -> #(412, "Precondition Failed")
    error.UnsupportedMediaType -> #(415, "Unsupported Media Type")
    error.Validation -> #(422, "Unprocessable Entity")
    error.ResourceExhausted -> #(429, "Too Many Requests")
    error.Internal -> #(500, "Internal Server Error")
    error.Unavailable -> #(503, "Service Unavailable")
  }
}
