import gleam/int
import gleam/option.{None}
import gleam/time/timestamp
import modules/security/application/dto.{
  type CheckBlockInput, type CheckBlockOutput, CheckBlockOutput,
}
import modules/security/domain/security_repository.{type SecurityRepository}
import modules/security/domain/user_security_block
import shared/domain/error.{type AppError}

pub type Deps {
  Deps(repository: SecurityRepository, log_warning: fn(String) -> Nil)
}

const not_blocked =
  CheckBlockOutput(blocked: False, reason: "", blocked_until: None)

pub fn execute(
  deps: Deps,
  input: CheckBlockInput,
) -> Result(CheckBlockOutput, AppError) {
  case deps.repository.get_active_block(input.user_id) {
    Error(err) ->
      case error.is_not_found(err) {
        True -> Ok(not_blocked)
        False -> Error(err)
      }
    Ok(active) ->
      case user_security_block.expired(active, timestamp.system_time()) {
        False ->
          Ok(CheckBlockOutput(
            blocked: True,
            reason: active.reason,
            blocked_until: active.blocked_until,
          ))
        True -> {
          case deps.repository.auto_unblock(input.user_id) {
            Ok(Nil) -> Nil
            Error(err) ->
              deps.log_warning(
                "failed to lift expired block user_id="
                <> int.to_string(input.user_id)
                <> " err="
                <> err.message,
              )
          }
          Ok(not_blocked)
        }
      }
  }
}
