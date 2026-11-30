import modules/security/application/services/security_contract
import modules/security/application/usecases/check_block
import modules/security/application/usecases/record_activity
import modules/security/application/usecases/unblock_user
import modules/security/contract/security.{
  type ActivityReporter, type BlockChecker,
}
import modules/security/domain/policy.{type Policy}
import modules/security/domain/security_repository.{type SecurityRepository}
import modules/security/infra/http/security_controller.{
  type SecurityController, SecurityController,
}
import modules/security/infra/persistence/pg_security_repository
import pog
import shared/infra/observability/instrument.{instrument}
import wisp

pub type SecurityModule {
  SecurityModule(
    controller: SecurityController,
    block_checker: BlockChecker,
    activity_reporter: ActivityReporter,
  )
}

pub fn new(db: pog.Connection) -> SecurityModule {
  build(pg_security_repository.new(db), policy.default(), wisp.log_warning)
}

pub fn build(
  repository: SecurityRepository,
  policy: Policy,
  log_warning: fn(String) -> Nil,
) -> SecurityModule {
  let record = record_activity.Deps(repository:, policy:, log_warning:)
  let check = check_block.Deps(repository:, log_warning:)
  let unblock = unblock_user.Deps(repository:, log_warning:)

  SecurityModule(
    block_checker: security_contract.block_checker(
      instrument("security.check_block", check_block.execute(check, _)),
    ),
    activity_reporter: security_contract.activity_reporter(
      instrument("security.record_activity", record_activity.execute(record, _)),
    ),
    controller: SecurityController(
      unblock_user: instrument("security.unblock_user", unblock_user.execute(
        unblock,
        _,
      )),
    ),
  )
}
