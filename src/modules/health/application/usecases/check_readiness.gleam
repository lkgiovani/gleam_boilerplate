import modules/health/application/dto.{
  type CheckReadinessOutput, CheckReadinessOutput,
}
import modules/health/domain/probes.{type Probes}
import modules/health/domain/readiness
import shared/domain/error.{type AppError}

pub fn execute(
  probes: Probes,
  _input: Nil,
) -> Result(CheckReadinessOutput, AppError) {
  let report =
    readiness.from_checks([
      #("database", probes.database()),
      #("cache", probes.cache()),
    ])
  Ok(CheckReadinessOutput(
    status: readiness.status(report),
    components: report.components,
  ))
}
