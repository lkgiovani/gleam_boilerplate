import gleam/string
import pog
import shared/domain/error.{type AppError}

pub fn single(
  result: Result(pog.Returned(a), pog.QueryError),
  entity entity: String,
  not_found not_found: AppError,
) -> Result(a, AppError) {
  case result {
    Ok(pog.Returned(rows: [row, ..], ..)) -> Ok(row)
    Ok(_) -> Error(not_found)
    Error(err) -> Error(to_app_error(err, entity))
  }
}

pub fn affected_one(
  result: Result(pog.Returned(a), pog.QueryError),
  entity entity: String,
  not_found not_found: AppError,
) -> Result(Nil, AppError) {
  case result {
    Ok(pog.Returned(count: 0, ..)) -> Error(not_found)
    Ok(_) -> Ok(Nil)
    Error(err) -> Error(to_app_error(err, entity))
  }
}

pub fn done(
  result: Result(pog.Returned(a), pog.QueryError),
  entity entity: String,
) -> Result(Nil, AppError) {
  case result {
    Ok(_) -> Ok(Nil)
    Error(err) -> Error(to_app_error(err, entity))
  }
}

/// How many rows a statement affected.
pub fn count(
  result: Result(pog.Returned(a), pog.QueryError),
  entity entity: String,
) -> Result(Int, AppError) {
  case result {
    Ok(returned) -> Ok(returned.count)
    Error(err) -> Error(to_app_error(err, entity))
  }
}

pub fn transaction(
  db: pog.Connection,
  scope: fn(pog.Connection) -> stores,
) -> fn(fn(stores) -> Result(a, AppError)) -> Result(a, AppError) {
  fn(work) {
    case pog.transaction(db, fn(conn) { work(scope(conn)) }) {
      Ok(value) -> Ok(value)
      Error(pog.TransactionRolledBack(err)) -> Error(err)
      Error(pog.TransactionQueryError(err)) ->
        Error(to_app_error(err, "transaction"))
    }
  }
}

pub fn to_app_error(err: pog.QueryError, entity: String) -> AppError {
  let cause = string.inspect(err)
  case err {
    pog.ConstraintViolated(message:, ..) -> {
      let violates = string.contains(message, _)
      case
        violates("unique constraint"),
        violates("foreign key constraint"),
        violates("check constraint")
      {
        True, _, _ -> error.conflict(entity <> " already exists")
        _, True, _ ->
          error.failed_precondition(entity <> " references a missing row")
        _, _, True ->
          error.validation(entity <> " violates a check constraint", [])
        _, _, _ -> error.internal("db operation on " <> entity <> " failed")
      }
      |> error.with_cause(cause)
    }
    _ ->
      error.internal("db operation on " <> entity <> " failed")
      |> error.with_cause(cause)
  }
}
