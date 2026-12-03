import gleam/option.{type Option, None, Some}

pub type ErrorCode {
  InvalidArgument
  Validation
  Unauthenticated
  PermissionDenied
  NotFound
  Conflict
  FailedPrecondition
  Expired
  ResourceExhausted
  UnsupportedMediaType
  Unavailable
  Internal
}

pub type AppError {
  AppError(
    code: ErrorCode,
    message: String,
    details: List(#(String, String)),
    reportable: Bool,
    cause: Option(String),
  )
}

fn new(code: ErrorCode, message: String, reportable: Bool) -> AppError {
  AppError(code:, message:, details: [], reportable:, cause: None)
}

pub fn invalid_argument(message: String) -> AppError {
  new(InvalidArgument, message, False)
}

pub fn validation(
  message: String,
  details: List(#(String, String)),
) -> AppError {
  AppError(..new(Validation, message, False), details:)
}

pub fn unauthenticated(message: String) -> AppError {
  new(Unauthenticated, message, False)
}

pub fn permission_denied(message: String) -> AppError {
  new(PermissionDenied, message, False)
}

pub fn not_found(message: String) -> AppError {
  new(NotFound, message, False)
}

pub fn conflict(message: String) -> AppError {
  new(Conflict, message, False)
}

pub fn failed_precondition(message: String) -> AppError {
  new(FailedPrecondition, message, False)
}

pub fn expired(message: String) -> AppError {
  new(Expired, message, False)
}

pub fn resource_exhausted(message: String) -> AppError {
  new(ResourceExhausted, message, False)
}

pub fn unsupported_media_type(message: String) -> AppError {
  new(UnsupportedMediaType, message, False)
}

pub fn unavailable(message: String) -> AppError {
  new(Unavailable, message, True)
}

pub fn internal(message: String) -> AppError {
  new(Internal, message, True)
}

pub fn with_cause(error: AppError, cause: String) -> AppError {
  AppError(..error, cause: Some(cause))
}

pub fn is_not_found(error: AppError) -> Bool {
  error.code == NotFound
}

pub fn code_name(code: ErrorCode) -> String {
  case code {
    InvalidArgument -> "INVALID_ARGUMENT"
    Validation -> "VALIDATION"
    Unauthenticated -> "UNAUTHENTICATED"
    PermissionDenied -> "PERMISSION_DENIED"
    NotFound -> "NOT_FOUND"
    Conflict -> "CONFLICT"
    FailedPrecondition -> "FAILED_PRECONDITION"
    Expired -> "EXPIRED"
    ResourceExhausted -> "RESOURCE_EXHAUSTED"
    UnsupportedMediaType -> "UNSUPPORTED_MEDIA_TYPE"
    Unavailable -> "UNAVAILABLE"
    Internal -> "INTERNAL"
  }
}
