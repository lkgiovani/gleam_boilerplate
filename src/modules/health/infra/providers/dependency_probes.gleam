import gleam/option.{None}
import modules/health/domain/probes.{type Probes, Probes}
import pog
import valkyrie

pub fn new(db: pog.Connection, redis: valkyrie.Connection) -> Probes {
  Probes(
    database: fn() {
      case pog.query("SELECT 1") |> pog.timeout(2000) |> pog.execute(db) {
        Ok(_) -> True
        Error(_) -> False
      }
    },
    cache: fn() {
      case valkyrie.ping(redis, None, 2000) {
        Ok(_) -> True
        Error(_) -> False
      }
    },
  )
}
