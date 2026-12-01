//// OpenTelemetry for the whole service: traces, metrics and logs exported
//// with OTLP (http/protobuf) to OTEL_EXPORTER_OTLP_ENDPOINT, as the
//// TypeScript service does. The collector of `docker-compose.yaml` forwards
//// them to Tempo, Prometheus and Loki.

pub type TelemetryConfig {
  TelemetryConfig(
    service_name: String,
    service_version: String,
    /// `deployment.environment.name` (dev, test, production).
    environment: String,
    metric_export_interval_ms: Int,
  )
}

/// Must run first in `main`, before anything records telemetry.
pub fn setup(config: TelemetryConfig) -> Nil {
  setup_ffi(
    config.service_name,
    config.service_version,
    config.environment,
    config.metric_export_interval_ms,
  )
}

@external(erlang, "telemetry_ffi", "setup")
fn setup_ffi(
  service_name: String,
  service_version: String,
  environment: String,
  metric_export_interval_ms: Int,
) -> Nil

@external(erlang, "telemetry_ffi", "request_started")
pub fn request_started(method: String, route: String) -> Nil

@external(erlang, "telemetry_ffi", "request_finished")
pub fn request_finished(
  method: String,
  route: String,
  status: Int,
  seconds: Float,
) -> Nil

@external(erlang, "telemetry_ffi", "request_body_size")
pub fn request_body_size(method: String, route: String, bytes: Int) -> Nil

@external(erlang, "telemetry_ffi", "set_request_id")
pub fn set_request_id(request_id: String) -> Nil
