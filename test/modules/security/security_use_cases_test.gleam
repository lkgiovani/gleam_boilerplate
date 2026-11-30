import gleam/list
import gleam/option.{None, Some}
import gleam/time/duration
import gleam/time/timestamp
import modules/security/application/dto.{
  CheckBlockInput, CheckBlockOutput, RecordActivityInput, UnblockUserInput,
}
import modules/security/application/usecases/check_block
import modules/security/application/usecases/record_activity
import modules/security/application/usecases/unblock_user
import modules/security/domain/errors
import modules/security/domain/policy
import modules/security/domain/security_repository.{
  type SecurityRepository, SecurityRepository,
}
import modules/security/domain/suspicious_activity.{type Severity, Critical, Low}
import modules/security/domain/user_security_block
import support/in_memory_security_repository.{type SecurityTables}
import support/table

fn setup() -> #(SecurityTables, SecurityRepository) {
  let tables = in_memory_security_repository.tables()
  #(tables, in_memory_security_repository.new(tables))
}

fn record(
  repository: SecurityRepository,
  severity: Severity,
  admin: Bool,
) -> Result(Nil, _) {
  record_activity.execute(
    record_activity.Deps(
      repository:,
      policy: policy.default(),
      log_warning: fn(_) { Nil },
    ),
    RecordActivityInput(
      user_id: 42,
      user_is_admin: admin,
      activity_type: suspicious_activity.UnauthorizedAccess,
      severity:,
      endpoint: "/api/test",
      ip_address: Some("127.0.0.1"),
      user_agent: None,
    ),
  )
}

fn record_times(repository, severity, admin, times) -> Nil {
  case times {
    0 -> Nil
    _ -> {
      let assert Ok(Nil) = record(repository, severity, admin)
      record_times(repository, severity, admin, times - 1)
    }
  }
}

fn block_until(
  repository: SecurityRepository,
  until: timestamp.Timestamp,
) -> Nil {
  let assert Ok(_) =
    repository.block_user(user_security_block.create(
      user_id: 42,
      reason: "Auto-block",
      suspicious_activity_count: 3,
      blocked_at: timestamp.system_time(),
      blocked_until: Some(until),
    ))
  Nil
}

fn check(repository: SecurityRepository) -> dto.CheckBlockOutput {
  let assert Ok(output) =
    check_block.execute(
      check_block.Deps(repository:, log_warning: fn(_) { Nil }),
      CheckBlockInput(user_id: 42),
    )
  output
}

pub fn low_activities_are_recorded_and_never_block_test() {
  let #(tables, repository) = setup()
  record_times(repository, Low, False, 5)

  assert list.length(table.values(tables.activities)) == 5
  assert table.values(tables.blocks) == []
}

pub fn the_third_critical_activity_blocks_for_about_24_hours_test() {
  let #(tables, repository) = setup()

  record_times(repository, Critical, False, 2)
  assert table.values(tables.blocks) == []

  record_times(repository, Critical, False, 1)
  let assert [block] = table.values(tables.blocks)
  assert block.suspicious_activity_count == 3
  let assert Some(until) = block.blocked_until
  let remaining =
    timestamp.difference(timestamp.system_time(), until) |> duration.to_seconds
  assert remaining >. 23.0 *. 3600.0 && remaining <. 25.0 *. 3600.0
}

pub fn administrators_are_exempt_test() {
  let #(tables, repository) = setup()
  record_times(repository, Critical, True, 5)

  assert table.values(tables.blocks) == []
}

pub fn an_existing_active_block_is_kept_test() {
  let #(tables, repository) = setup()
  record_times(repository, Critical, False, 5)

  assert list.length(table.values(tables.blocks)) == 1
}

pub fn losing_the_race_to_a_concurrent_block_is_not_an_error_test() {
  let #(tables, repository) = setup()
  block_until(
    repository,
    timestamp.add(timestamp.system_time(), duration.hours(1)),
  )
  let racing =
    SecurityRepository(..repository, get_active_block: fn(_) {
      Error(errors.no_active_block())
    })

  record_times(racing, Critical, False, 3)
  assert list.length(table.values(tables.blocks)) == 1
}

pub fn a_user_without_an_active_block_is_not_blocked_test() {
  let #(_, repository) = setup()

  assert check(repository)
    == CheckBlockOutput(blocked: False, reason: "", blocked_until: None)
}

pub fn an_active_block_is_reported_with_its_reason_and_end_test() {
  let #(_, repository) = setup()
  let until = timestamp.add(timestamp.system_time(), duration.hours(1))
  block_until(repository, until)

  assert check(repository)
    == CheckBlockOutput(
      blocked: True,
      reason: "Auto-block",
      blocked_until: Some(until),
    )
}

pub fn an_expired_block_is_lifted_lazily_test() {
  let #(tables, repository) = setup()
  block_until(
    repository,
    timestamp.add(timestamp.system_time(), duration.hours(-1)),
  )

  assert !check(repository).blocked
  let assert [block] = table.values(tables.blocks)
  assert option.is_some(block.unblocked_at)
  assert block.unblocked_by == None
}

pub fn unblock_lifts_the_block_on_behalf_of_the_admin_test() {
  let #(tables, repository) = setup()
  block_until(
    repository,
    timestamp.add(timestamp.system_time(), duration.hours(1)),
  )
  let unblock = fn() {
    unblock_user.execute(
      unblock_user.Deps(repository:, log_warning: fn(_) { Nil }),
      UnblockUserInput(user_id: 42, unblocked_by: 1),
    )
  }

  assert unblock() == Ok(Nil)
  let assert [block] = table.values(tables.blocks)
  assert block.unblocked_by == Some(1)

  let assert Error(err) = unblock()
  assert err.message == "No active block found for user"
}
