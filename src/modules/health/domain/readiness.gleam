import gleam/list

pub type HealthStatus {
  Healthy
  Unhealthy
}

pub type ReadinessReport {
  ReadinessReport(components: List(#(String, HealthStatus)))
}

pub fn from_checks(checks: List(#(String, Bool))) -> ReadinessReport {
  ReadinessReport(
    list.map(checks, fn(check) {
      case check.1 {
        True -> #(check.0, Healthy)
        False -> #(check.0, Unhealthy)
      }
    }),
  )
}

pub fn status(report: ReadinessReport) -> HealthStatus {
  case list.all(report.components, fn(component) { component.1 == Healthy }) {
    True -> Healthy
    False -> Unhealthy
  }
}
