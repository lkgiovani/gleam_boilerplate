import gleeunit
import wisp

pub fn main() -> Nil {
  wisp.set_logger_level(wisp.CriticalLevel)
  gleeunit.main()
}
