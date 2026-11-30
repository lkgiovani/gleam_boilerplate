import envoy
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import modules/auth/container.{type Config as AuthConfig, Config as AuthConfig}
import modules/auth/infra/providers/jwt_token_provider.{JwtConfig}
import modules/auth/infra/providers/smtp_verification_mailer.{SmtpConfig}
import valkyrie
import wisp

pub type Config {
  Config(
    service_name: String,
    log_level: wisp.LogLevel,
    port: Int,
    database_url: String,
    database_max_connections: Int,
    redis: valkyrie.Config,
    auth: AuthConfig,
    secret_key_base: String,
  )
}

pub fn load() -> Result(Config, List(String)) {
  let problems = []
  let #(log_level, problems) = check(log_level(), wisp.InfoLevel, problems)
  let #(port, problems) = check(positive_int("PORT", 3333), 0, problems)
  let #(database_url, problems) = check(required("DATABASE_URL"), "", problems)
  let #(max_connections, problems) =
    check(positive_int("DATABASE_MAX_CONNECTIONS", 10), 0, problems)
  let #(redis_port, problems) =
    check(positive_int("REDIS_PORT", 6379), 0, problems)
  let #(access_secret, problems) =
    check(secret("JWT_ACCESS_SECRET"), "", problems)
  let #(refresh_secret, problems) =
    check(secret("JWT_REFRESH_SECRET"), "", problems)
  let #(access_expiry, problems) =
    check(positive_int("JWT_ACCESS_EXPIRY_MIN", 15), 0, problems)
  let #(refresh_expiry, problems) =
    check(positive_int("JWT_REFRESH_EXPIRY_DAYS", 7), 0, problems)
  let #(smtp_port, problems) =
    check(positive_int("SMTP_PORT", 1025), 0, problems)

  case problems {
    [_, ..] -> Error(list.reverse(problems))
    [] ->
      Ok(Config(
        service_name: optional("SERVICE_NAME", "my-service"),
        log_level:,
        port:,
        database_url:,
        database_max_connections: max_connections,
        redis: valkyrie.default_config()
          |> valkyrie.host(optional("REDIS_HOST", "localhost"))
          |> valkyrie.port(redis_port)
          |> valkyrie.auth(case maybe("REDIS_PASSWORD") {
            Some(password) -> valkyrie.PasswordOnly(password)
            None -> valkyrie.NoAuth
          }),
        auth: AuthConfig(
          jwt: JwtConfig(
            access_secret:,
            refresh_secret:,
            access_expiry_minutes: access_expiry,
            refresh_expiry_days: refresh_expiry,
            issuer: optional("JWT_ISSUER", "saas-boilerplate"),
          ),
          smtp: SmtpConfig(
            host: optional("SMTP_HOST", "localhost"),
            port: smtp_port,
            user: maybe("SMTP_USER"),
            password: maybe("SMTP_PASSWORD"),
            from_address: optional("EMAIL_FROM", "noreply@example.com"),
            from_name: optional("EMAIL_FROM_NAME", "SaaS Boilerplate"),
            base_url: optional("APP_BASE_URL", "http://localhost:3333"),
          ),
        ),
        secret_key_base: optional("SECRET_KEY_BASE", wisp.random_string(64)),
      ))
  }
}

fn check(
  result: Result(a, String),
  placeholder: a,
  problems: List(String),
) -> #(a, List(String)) {
  case result {
    Ok(value) -> #(value, problems)
    Error(problem) -> #(placeholder, [problem, ..problems])
  }
}

fn maybe(name: String) -> Option(String) {
  case envoy.get(name) {
    Ok("") | Error(Nil) -> None
    Ok(value) -> Some(value)
  }
}

fn optional(name: String, default: String) -> String {
  option.unwrap(maybe(name), default)
}

fn required(name: String) -> Result(String, String) {
  case maybe(name) {
    Some(value) -> Ok(value)
    None -> Error(name <> ": required")
  }
}

fn secret(name: String) -> Result(String, String) {
  case required(name) {
    Ok(value) ->
      case string.length(value) >= 32 {
        True -> Ok(value)
        False -> Error(name <> ": must have at least 32 characters")
      }
    Error(problem) -> Error(problem)
  }
}

fn positive_int(name: String, default: Int) -> Result(Int, String) {
  case maybe(name) {
    None -> Ok(default)
    Some(raw) ->
      case int.parse(raw) {
        Ok(value) if value > 0 -> Ok(value)
        _ -> Error(name <> ": must be a positive integer, got " <> raw)
      }
  }
}

fn log_level() -> Result(wisp.LogLevel, String) {
  case optional("LOG_LEVEL", "info") {
    "debug" -> Ok(wisp.DebugLevel)
    "info" -> Ok(wisp.InfoLevel)
    "warn" -> Ok(wisp.WarningLevel)
    "error" -> Ok(wisp.ErrorLevel)
    other ->
      Error("LOG_LEVEL: expected debug | info | warn | error, got " <> other)
  }
}
