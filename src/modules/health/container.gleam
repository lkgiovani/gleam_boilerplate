import gleam/time/timestamp.{type Timestamp}
import modules/health/application/usecases/check_health
import modules/health/application/usecases/check_readiness
import modules/health/domain/probes.{type Probes}
import modules/health/infra/http/health_controller.{
  type HealthController, HealthController,
}
import modules/health/infra/providers/dependency_probes
import pog
import shared/infra/observability/instrument.{instrument}
import valkyrie

pub fn new(
  db: pog.Connection,
  redis: valkyrie.Connection,
  started_at: Timestamp,
) -> HealthController {
  build(dependency_probes.new(db, redis), started_at)
}

pub fn build(probes: Probes, started_at: Timestamp) -> HealthController {
  HealthController(
    check_health: instrument("health.check_health", check_health.execute(
      started_at,
      _,
    )),
    check_readiness: instrument(
      "health.check_readiness",
      check_readiness.execute(probes, _),
    ),
  )
}
