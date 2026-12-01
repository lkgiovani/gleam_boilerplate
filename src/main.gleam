import app/config
import app/container
import app/router
import app/telemetry
import gleam/erlang/process
import gleam/http/request.{type Request}
import gleam/int
import gleam/io
import gleam/option.{Some}
import gleam/otp/static_supervisor as supervisor
import gleam/string
import mist
import pog
import shared/infra/http/request as http_request
import valkyrie
import wisp
import wisp/wisp_mist

pub fn main() -> Nil {
  wisp.configure_logger()

  let config = case config.load() {
    Ok(config) -> config
    Error(problems) ->
      exit(
        "Invalid environment variables:\n  " <> string.join(problems, "\n  "),
      )
  }
  wisp.set_logger_level(config.log_level)
  telemetry.setup(config.telemetry)

  let db_name = process.new_name("database")
  let db_config = case pog.url_config(db_name, config.database_url) {
    Ok(db_config) ->
      db_config
      |> pog.pool_size(config.database_max_connections)
      // pgo creates a span per query (db.system=postgresql).
      |> pog.trace(True)
    Error(Nil) ->
      exit("DATABASE_URL: expected postgres://user:pass@host:port/db")
  }
  let redis_name = process.new_name("redis")

  let ctx =
    container.new(
      config,
      pog.named_connection(db_name),
      valkyrie.named_connection(redis_name),
    )

  let handle =
    wisp_mist.handler(router.handle_request(_, ctx), config.secret_key_base)
  let web =
    with_client_ip(handle)
    |> mist.new
    |> mist.bind("0.0.0.0")
    |> mist.port(config.port)
    |> mist.supervised

  let assert Ok(_) =
    supervisor.new(supervisor.OneForOne)
    |> supervisor.add(pog.supervised(db_config))
    |> supervisor.add(valkyrie.supervised_pool(
      config: config.redis,
      size: 10,
      name: Some(redis_name),
      timeout: 5000,
    ))
    |> supervisor.add(web)
    |> supervisor.start

  wisp.log_info(
    config.service_name <> " is running on port " <> int.to_string(config.port),
  )
  process.sleep_forever()
}

fn with_client_ip(
  handle: fn(Request(mist.Connection)) -> response,
) -> fn(Request(mist.Connection)) -> response {
  fn(req: Request(mist.Connection)) {
    let ip = case mist.get_connection_info(req.body) {
      Ok(info) -> mist.ip_address_to_string(info.ip_address)
      Error(Nil) -> ""
    }
    req |> request.set_header(http_request.client_ip_header, ip) |> handle
  }
}

fn exit(message: String) -> a {
  io.println_error(message)
  halt(1)
}

@external(erlang, "erlang", "halt")
fn halt(status: Int) -> a
