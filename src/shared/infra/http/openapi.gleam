//// Describes HTTP routes as OpenAPI 3 operations. Each module lists its own
//// routes (`infra/http/*_docs.gleam`) and app/docs.gleam assembles the
//// document. The same list resolves the route template of a request
//// (`/api/plans/:slug`), used as the `http.route` of spans and metrics.

import gleam/bool
import gleam/dict
import gleam/http.{type Method}
import gleam/int
import gleam/json.{type Json}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string

pub type Route {
  Route(
    method: Method,
    /// OpenAPI form: `/api/plans/{slug}`.
    path: String,
    summary: String,
    description: Option(String),
    tag: String,
    secured: Bool,
    path_params: List(#(String, Json)),
    query_params: List(#(String, Json)),
    body: Option(Json),
    responses: List(#(Int, Option(Json))),
  )
}

pub fn route(
  method: Method,
  path: String,
  summary: String,
  tag: String,
) -> Route {
  Route(
    method:,
    path:,
    summary:,
    description: None,
    tag:,
    secured: False,
    path_params: [],
    query_params: [],
    body: None,
    responses: [],
  )
}

pub fn describe(route: Route, description: String) -> Route {
  Route(..route, description: Some(description))
}

/// The route needs `Authorization: Bearer <token>` (or the access_token
/// cookie).
pub fn secured(route: Route) -> Route {
  Route(..route, secured: True)
}

/// Path parameters not declared here are documented as strings.
pub fn path_param(route: Route, name: String, schema: Json) -> Route {
  Route(..route, path_params: list.key_set(route.path_params, name, schema))
}

pub fn query_param(route: Route, name: String, schema: Json) -> Route {
  Route(..route, query_params: list.key_set(route.query_params, name, schema))
}

/// A JSON request body.
pub fn body(route: Route, schema: Json) -> Route {
  Route(..route, body: Some(schema))
}

pub fn response(route: Route, status: Int, schema: Json) -> Route {
  Route(..route, responses: list.key_set(route.responses, status, Some(schema)))
}

/// A response without body (204, or a webhook acknowledgment).
pub fn empty_response(route: Route, status: Int) -> Route {
  Route(..route, responses: list.key_set(route.responses, status, None))
}

/// The standard error body for each status.
pub fn errors(route: Route, statuses: List(Int)) -> Route {
  list.fold(statuses, route, fn(route, status) {
    response(route, status, error(status))
  })
}

// JSON Schema

pub fn string() -> Json {
  json.object([#("type", json.string("string"))])
}

pub fn integer() -> Json {
  json.object([#("type", json.string("integer"))])
}

pub fn positive_integer() -> Json {
  json.object([#("type", json.string("integer")), #("minimum", json.int(1))])
}

pub fn number() -> Json {
  json.object([#("type", json.string("number"))])
}

pub fn boolean() -> Json {
  json.object([#("type", json.string("boolean"))])
}

pub fn date_time() -> Json {
  json.object([
    #("type", json.string("string")),
    #("format", json.string("date-time")),
  ])
}

pub fn one_of(values: List(String)) -> Json {
  json.object([
    #("type", json.string("string")),
    #("enum", json.array(values, json.string)),
  ])
}

pub fn nullable(schema: Json) -> Json {
  json.object([#("anyOf", json.preprocessed_array([schema, null_schema()]))])
}

pub fn array(items: Json) -> Json {
  json.object([#("type", json.string("array")), #("items", items)])
}

/// Any JSON value.
pub fn any() -> Json {
  json.object([])
}

/// A JSON object with free-form fields.
pub fn map(values: Json) -> Json {
  json.object([
    #("type", json.string("object")),
    #("additionalProperties", values),
  ])
}

/// An object with its required and optional fields.
pub fn object(
  required: List(#(String, Json)),
  optional: List(#(String, Json)),
) -> Json {
  json.object([
    #("type", json.string("object")),
    #("properties", json.object(list.append(required, optional))),
    #(
      "required",
      json.array(list.map(required, fn(field) { field.0 }), json.string),
    ),
  ])
}

/// `{ "message": string }`, the body of endpoints that only confirm an action.
pub fn message() -> Json {
  object([#("message", string())], [])
}

/// `{ status, error, message }` (+ `details` for 422), as `response.error`
/// writes it.
pub fn error(status: Int) -> Json {
  let required = [
    #(
      "status",
      json.object([
        #("type", json.string("integer")),
        #("const", json.int(status)),
      ]),
    ),
    #(
      "error",
      json.object([
        #("type", json.string("string")),
        #("const", json.string(reason(status))),
      ]),
    ),
    #("message", string()),
  ]
  case status {
    422 -> object(required, [#("details", map(string()))])
    _ -> object(required, [])
  }
}

// Document

pub fn document(title: String, version: String, routes: List(Route)) -> Json {
  let paths =
    routes
    |> list.group(fn(route) { route.path })
    |> dict.to_list
    |> list.sort(fn(a, b) { string.compare(a.0, b.0) })
    |> list.map(fn(entry) {
      let #(path, routes) = entry
      #(path, json.object(list.reverse(list.map(routes, operation))))
    })

  json.object([
    #("openapi", json.string("3.1.0")),
    #(
      "info",
      json.object([
        #("title", json.string(title)),
        #("version", json.string(version)),
      ]),
    ),
    #("paths", json.object(paths)),
    #(
      "components",
      json.object([
        #(
          "securitySchemes",
          json.object([
            #(
              "bearerAuth",
              json.object([
                #("type", json.string("http")),
                #("scheme", json.string("bearer")),
                #("bearerFormat", json.string("JWT")),
              ]),
            ),
          ]),
        ),
      ]),
    ),
  ])
}

fn operation(route: Route) -> #(String, Json) {
  let path_params =
    template_params(route.path)
    |> list.map(fn(name) {
      let schema = list.key_find(route.path_params, name) |> option.from_result
      parameter(name, "path", True, option.unwrap(schema, string()))
    })
  let query_params =
    list.map(route.query_params, fn(param) {
      parameter(param.0, "query", False, param.1)
    })
  let fields =
    [
      Some(#("summary", json.string(route.summary))),
      option.map(route.description, fn(text) {
        #("description", json.string(text))
      }),
      Some(#("tags", json.array([route.tag], json.string))),
      case route.secured {
        True ->
          Some(#(
            "security",
            json.preprocessed_array([
              json.object([#("bearerAuth", json.preprocessed_array([]))]),
            ]),
          ))
        False -> None
      },
      case list.append(path_params, query_params) {
        [] -> None
        params -> Some(#("parameters", json.preprocessed_array(params)))
      },
      option.map(route.body, fn(schema) {
        #(
          "requestBody",
          json.object([
            #("required", json.bool(True)),
            #("content", json_content(schema)),
          ]),
        )
      }),
      Some(#("responses", responses(route.responses))),
    ]
    |> option.values
  #(string.lowercase(http.method_to_string(route.method)), json.object(fields))
}

fn parameter(name: String, location: String, required: Bool, schema: Json) {
  json.object([
    #("name", json.string(name)),
    #("in", json.string(location)),
    #("required", json.bool(required)),
    #("schema", schema),
  ])
}

fn responses(responses: List(#(Int, Option(Json)))) -> Json {
  case responses {
    [] ->
      json.object([#("200", json.object([#("description", json.string("OK"))]))])
    _ ->
      responses
      |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
      |> list.map(fn(entry) {
        let #(status, schema) = entry
        let description = #("description", json.string(reason(status)))
        #(
          int.to_string(status),
          json.object(case schema {
            Some(schema) -> [description, #("content", json_content(schema))]
            None -> [description]
          }),
        )
      })
      |> json.object
  }
}

fn json_content(schema: Json) -> Json {
  json.object([#("application/json", json.object([#("schema", schema)]))])
}

fn null_schema() -> Json {
  json.object([#("type", json.string("null"))])
}

// Matching requests

/// The documented route a request falls on. Literal segments beat parameters,
/// so `GET /api/users/me` is not taken for `GET /api/users/{id}`.
pub fn match(
  routes: List(Route),
  method: Method,
  segments: List(String),
) -> Result(Route, Nil) {
  let method = case method {
    http.Head -> http.Get
    other -> other
  }
  routes
  |> list.filter_map(fn(route) {
    use <- bool.guard(route.method != method, Error(Nil))
    score(path_segments(route.path), segments, 0)
    |> result.map(fn(literals) { #(literals, route) })
  })
  |> list.sort(fn(a, b) { int.compare(b.0, a.0) })
  |> list.first
  |> result.map(fn(best) { best.1 })
}

/// `/api/plans/{slug}` as the HTTP frameworks write it: `/api/plans/:slug`.
pub fn express_path(path: String) -> String {
  path
  |> path_segments
  |> list.map(fn(segment) {
    case param_name(segment) {
      Ok(name) -> ":" <> name
      Error(Nil) -> segment
    }
  })
  |> string.join("/")
  |> string.append("/", _)
}

fn score(
  template: List(String),
  segments: List(String),
  literals: Int,
) -> Result(Int, Nil) {
  case template, segments {
    [], [] -> Ok(literals)
    [expected, ..template], [actual, ..segments] ->
      case param_name(expected) {
        Ok(_) -> score(template, segments, literals)
        Error(Nil) if expected == actual ->
          score(template, segments, literals + 1)
        Error(Nil) -> Error(Nil)
      }
    _, _ -> Error(Nil)
  }
}

fn path_segments(path: String) -> List(String) {
  string.split(path, "/") |> list.filter(fn(segment) { segment != "" })
}

fn template_params(path: String) -> List(String) {
  path_segments(path) |> list.filter_map(param_name)
}

fn param_name(segment: String) -> Result(String, Nil) {
  case string.starts_with(segment, "{"), string.ends_with(segment, "}") {
    True, True -> Ok(segment |> string.drop_start(1) |> string.drop_end(1))
    _, _ -> Error(Nil)
  }
}

fn reason(status: Int) -> String {
  case status {
    200 -> "OK"
    201 -> "Created"
    204 -> "No Content"
    400 -> "Bad Request"
    401 -> "Unauthorized"
    403 -> "Forbidden"
    404 -> "Not Found"
    409 -> "Conflict"
    410 -> "Gone"
    412 -> "Precondition Failed"
    422 -> "Unprocessable Entity"
    429 -> "Too Many Requests"
    500 -> "Internal Server Error"
    503 -> "Service Unavailable"
    _ -> "Response"
  }
}
