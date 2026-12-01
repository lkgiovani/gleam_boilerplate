//// Spans over the OpenTelemetry API. The current span lives in the process
//// dictionary, so nested `with_span` calls in the same request process become
//// children of each other (what AsyncLocalStorage does in Node). Without the
//// SDK running every call is a no-op.

pub type Attribute {
  StringAttribute(key: String, value: String)
  IntAttribute(key: String, value: Int)
  BoolAttribute(key: String, value: Bool)
}

pub type SpanKind {
  Internal
  Server
  Client
}

/// Runs `body` inside a child span of the current one. Every span also gets
/// the request id of the request being served, when there is one.
@external(erlang, "tracing_ffi", "with_span")
pub fn with_span(
  name: String,
  kind: SpanKind,
  attributes: List(Attribute),
  body: fn() -> a,
) -> a

/// Adds attributes to the current span.
@external(erlang, "tracing_ffi", "set_attributes")
pub fn set_attributes(attributes: List(Attribute)) -> Nil

/// Marks the current span as failed; `error_type` goes to `error.type`
/// (e.g. NOT_FOUND).
@external(erlang, "tracing_ffi", "set_error")
pub fn set_error(error_type: String, message: String) -> Nil

@external(erlang, "tracing_ffi", "update_name")
pub fn update_name(name: String) -> Nil

/// Makes the trace of an incoming request (W3C `traceparent` header) the
/// parent of the spans that follow.
@external(erlang, "tracing_ffi", "continue_trace")
pub fn continue_trace(headers: List(#(String, String))) -> Nil
