import gleeunit
import wisp

pub fn main() -> Nil {
  wisp.set_logger_level(wisp.CriticalLevel)
  silence_telemetry()
  gleeunit.main()
}

@external(erlang, "telemetry_test_ffi", "silence")
fn silence_telemetry() -> Nil
