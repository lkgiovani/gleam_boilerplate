import app/cleanup
import app/client_ip.{type TrustedProxies}
import app/config
import app/container
import app/router
import app/telemetry
import gleam/erlang/process
import gleam/http/request.{type Request}
import gleam/int
import gleam/io
import gleam/option.{None, Some}
import gleam/otp/static_supervisor as supervisor
import gleam/string
import mist
import pog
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
    Ok(db_config) -> {
      let db_config = case config.database_ssl {
        Some(ssl) -> pog.ssl(db_config, ssl)
        None -> db_config
      }
      db_config
      |> pog.pool_size(config.database_max_connections)
      // pgo creates a span per query (db.system=postgresql).
      |> pog.trace(True)
    }
    Error(Nil) ->
      exit("DATABASE_URL: expected postgres://user:pass@host:port/db")
  }
  let redis_name = process.new_name("redis")
  let db = pog.named_connection(db_name)

  let ctx = container.new(config, db, valkyrie.named_connection(redis_name))

  let handle =
    wisp_mist.handler(router.handle_request(_, ctx), config.secret_key_base)
  let web =
    with_client_ip(handle, config.trusted_proxies)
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
    |> supervisor.add(cleanup.supervised(
      container.cleanup_tasks(db),
      cleanup.default_interval_ms,
    ))
    |> supervisor.start

  wisp.log_info(
    config.service_name <> " is running on port " <> int.to_string(config.port),
  )
  process.sleep_forever()
}

/// Sets the client address the application sees (`x-client-ip`) from the
/// connection, and believes `X-Forwarded-For` only from trusted proxies.
fn with_client_ip(
  handle: fn(Request(mist.Connection)) -> response,
  proxies: TrustedProxies,
) -> fn(Request(mist.Connection)) -> response {
  fn(req: Request(mist.Connection)) {
    let peer = case mist.get_connection_info(req.body) {
      Ok(info) -> mist.ip_address_to_string(info.ip_address)
      Error(Nil) -> ""
    }
    request.Request(
      ..req,
      headers: client_ip.rewrite_headers(req.headers, proxies, peer),
    )
    |> handle
  }
}

fn exit(message: String) -> a {
  io.println_error(message)
  halt(1)
}

@external(erlang, "erlang", "halt")
fn halt(status: Int) -> a
