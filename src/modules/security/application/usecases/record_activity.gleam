import gleam/bool
import gleam/int
import gleam/result
import gleam/time/timestamp
import modules/security/application/dto.{type RecordActivityInput}
import modules/security/domain/policy.{type Policy}
import modules/security/domain/security_repository.{
  type SecurityRepository, AlreadyBlocked, Blocked,
}
import modules/security/domain/suspicious_activity
import shared/domain/error.{type AppError}

pub type Deps {
  Deps(
    repository: SecurityRepository,
    policy: Policy,
    log_warning: fn(String) -> Nil,
  )
}

pub fn execute(
  deps: Deps,
  input: RecordActivityInput,
) -> Result(Nil, AppError) {
  let now = timestamp.system_time()
  let activity =
    suspicious_activity.record(
      user_id: input.user_id,
      activity_type: input.activity_type,
      severity: input.severity,
      endpoint: input.endpoint,
      ip_address: input.ip_address,
      user_agent: input.user_agent,
      now:,
    )
  use _ <- result.try(deps.repository.create_suspicious_activity(activity))
  use <- bool.guard(
    !suspicious_activity.counts_towards_auto_block(activity),
    Ok(Nil),
  )

  use count <- result.try(deps.repository.count_by_user_and_severity(
    input.user_id,
    suspicious_activity.Critical,
    policy.window_start(deps.policy, now),
  ))
  use <- bool.guard(
    !policy.should_block(deps.policy, count, input.user_is_admin),
    Ok(Nil),
  )
  use already_blocked <- result.try(is_already_blocked(deps, input.user_id))
  use <- bool.guard(already_blocked, Ok(Nil))

  let block = policy.new_auto_block(deps.policy, input.user_id, count, now)
  use outcome <- result.map(deps.repository.block_user(block))
  case outcome {
    AlreadyBlocked -> Nil
    Blocked ->
      deps.log_warning(
        "user auto-blocked user_id="
        <> int.to_string(input.user_id)
        <> " count="
        <> int.to_string(count),
      )
  }
}

fn is_already_blocked(deps: Deps, user_id: Int) -> Result(Bool, AppError) {
  case deps.repository.get_active_block(user_id) {
    Ok(_) -> Ok(True)
    Error(err) ->
      case error.is_not_found(err) {
        True -> Ok(False)
        False -> Error(err)
      }
  }
}
