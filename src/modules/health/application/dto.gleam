import gleam/time/timestamp.{type Timestamp}
import modules/health/domain/readiness.{type HealthStatus}

pub type CheckHealthOutput {
  CheckHealthOutput(status: HealthStatus, timestamp: Timestamp, uptime: Float)
}

pub type CheckReadinessOutput {
  CheckReadinessOutput(
    status: HealthStatus,
    components: List(#(String, HealthStatus)),
  )
}
