import app/client_ip.{type TrustedProxies}
import app/telemetry.{type TelemetryConfig, TelemetryConfig}
import envoy
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/uri
import modules/auth/container.{type Config as AuthConfig, Config as AuthConfig}
import modules/auth/infra/providers/jwt_token_provider.{JwtConfig}
import modules/auth/infra/providers/smtp_verification_mailer.{SmtpConfig}
import modules/payments/container as payments_module
import modules/payments/infra/stripe/stripe_gateway.{StripeConfig}
import pog
import shared/infra/http/origin
import shared/infra/http/rate_limiter.{Limit}
import valkyrie
import wisp

pub const production = "production"

const min_secret_bytes = 32

/// What the secrets of examples and tutorials look like. A secret that
/// matches is public knowledge: whoever knows it signs any token.
const placeholder_markers = [
  "change-me", "changeme", "change_me", "placeholder", "your-secret",
  "your_secret", "example", "at-least-32",
]

pub type Config {
  Config(
    service_name: String,
    version: String,
    telemetry: TelemetryConfig,
    log_level: wisp.LogLevel,
    /// dev | test | production
    environment: String,
    port: Int,
    database_url: String,
    database_max_connections: Int,
    /// Overrides the `sslmode` of DATABASE_URL when set.
    database_ssl: Option(pog.Ssl),
    redis: valkyrie.Config,
    auth: AuthConfig,
    payments: payments_module.Config,
    /// The origins a checkout or billing portal may send the user back to.
    allowed_return_origins: List(String),
    /// The origins allowed to call the API from a browser.
    cors_allowed_origins: List(String),
    /// The proxies whose `X-Forwarded-For` is believed.
    trusted_proxies: TrustedProxies,
    /// Whether /docs and /docs/json are served.
    docs_enabled: Bool,
    /// Requests per minute and per client address, over the whole API.
    rate_limit_max: Int,
    secret_key_base: String,
  )
}

pub fn load() -> Result(Config, List(String)) {
  let problems = []
  let #(environment, problems) = check(environment(), "dev", problems)
  let in_production = environment == production

  let #(log_level, problems) = check(log_level(), wisp.InfoLevel, problems)
  let #(port, problems) = check(positive_int("PORT", 3333), 0, problems)
  let #(database_url, problems) = check(required("DATABASE_URL"), "", problems)
  let #(max_connections, problems) =
    check(positive_int("DATABASE_MAX_CONNECTIONS", 10), 0, problems)
  let #(database_ssl, problems) =
    check(database_ssl(database_url, in_production), None, problems)
  let #(redis_port, problems) =
    check(positive_int("REDIS_PORT", 6379), 0, problems)
  let #(redis_password, problems) =
    check(redis_password(in_production), None, problems)
  let #(access_secret, problems) =
    check(secret("JWT_ACCESS_SECRET"), "", problems)
  let #(refresh_secret, problems) =
    check(secret("JWT_REFRESH_SECRET"), "", problems)
  let #(_, problems) =
    check(
      distinct_secrets(
        "JWT_ACCESS_SECRET",
        access_secret,
        "JWT_REFRESH_SECRET",
        refresh_secret,
      ),
      Nil,
      problems,
    )
  let #(secret_key_base, problems) = check(secret_key_base(), "", problems)
  let #(access_expiry, problems) =
    check(positive_int("JWT_ACCESS_EXPIRY_MIN", 15), 0, problems)
  let #(refresh_expiry, problems) =
    check(positive_int("JWT_REFRESH_EXPIRY_DAYS", 7), 0, problems)
  let #(require_email_verification, problems) =
    check(boolean("REQUIRE_EMAIL_VERIFICATION", True), True, problems)
  let #(base_url, problems) = check(base_url(in_production), "", problems)
  let #(smtp_port, problems) =
    check(positive_int("SMTP_PORT", 1025), 0, problems)
  let #(smtp_require_tls, problems) =
    check(boolean("SMTP_REQUIRE_TLS", in_production), True, problems)
  let #(smtp_timeout, problems) =
    check(positive_int("SMTP_TIMEOUT_MS", 10_000), 0, problems)
  let #(from_address, problems) = check(from_address(), "", problems)
  let #(from_name, problems) = check(from_name(), "", problems)
  let #(rate_limit_max, problems) =
    check(positive_int("RATE_LIMIT_MAX", 100), 0, problems)
  let #(auth_ip_max, problems) =
    check(positive_int("AUTH_RATE_LIMIT_IP_MAX", 10), 0, problems)
  let #(auth_account_max, problems) =
    check(positive_int("AUTH_RATE_LIMIT_ACCOUNT_MAX", 10), 0, problems)
  let #(uniform_response_ms, problems) =
    check(non_negative_int("AUTH_UNIFORM_RESPONSE_MS", 300), 0, problems)
  let #(payments, problems) =
    check(payments(in_production), payments_module.Mock, problems)
  let #(cors_allowed_origins, problems) =
    check(origins("CORS_ALLOWED_ORIGINS", []), [], problems)
  let #(allowed_return_origins, problems) =
    check(
      origins("ALLOWED_RETURN_ORIGINS", case origin.of(base_url) {
        Ok(own) -> [own]
        Error(Nil) -> []
      }),
      [],
      problems,
    )
  let #(trusted_proxies, problems) =
    check(trusted_proxies(), client_ip.none(), problems)
  let #(docs_enabled, problems) =
    check(boolean("DOCS_ENABLED", !in_production), False, problems)
  let #(_, problems) = check(otlp_endpoint(), Nil, problems)
  let #(metric_interval, problems) =
    check(positive_int("OTEL_METRIC_EXPORT_INTERVAL", 60_000), 0, problems)

  case problems {
    [_, ..] -> Error(list.reverse(problems))
    [] ->
      Ok(Config(
        service_name: optional("SERVICE_NAME", "my-service"),
        version: optional("VERSION", "0.1.0"),
        telemetry: TelemetryConfig(
          service_name: optional("SERVICE_NAME", "my-service"),
          service_version: optional("VERSION", "0.1.0"),
          environment:,
          metric_export_interval_ms: metric_interval,
        ),
        log_level:,
        environment:,
        port:,
        database_url:,
        database_max_connections: max_connections,
        database_ssl:,
        redis: valkyrie.default_config()
          |> valkyrie.host(optional("REDIS_HOST", "localhost"))
          |> valkyrie.port(redis_port)
          |> valkyrie.auth(case redis_password {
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
            from_address:,
            from_name:,
            base_url:,
            require_tls: smtp_require_tls,
            timeout_ms: smtp_timeout,
          ),
          require_email_verification:,
          ip_limit: Limit(max: auth_ip_max, window_ms: 60_000),
          account_limit: Limit(max: auth_account_max, window_ms: 15 * 60_000),
          uniform_response_ms:,
        ),
        payments:,
        allowed_return_origins:,
        cors_allowed_origins:,
        trusted_proxies:,
        docs_enabled:,
        rate_limit_max:,
        secret_key_base:,
      ))
  }
}

/// A signing secret: long enough and not one copied from an example.
pub fn validate_secret(name: String, value: String) -> Result(String, String) {
  let lowered = string.lowercase(value)
  let placeholder =
    list.any(placeholder_markers, string.contains(lowered, _))
    || list.length(list.unique(string.to_graphemes(value))) < 8
  use <- bool.guard(
    string.byte_size(value) < min_secret_bytes,
    Error(
      name
      <> ": must have at least "
      <> int.to_string(min_secret_bytes)
      <> " bytes",
    ),
  )
  use <- bool.guard(
    placeholder,
    Error(
      name
      <> ": looks like a placeholder; generate one with `openssl rand -base64 48`",
    ),
  )
  Ok(value)
}

/// Two secrets that sign different kinds of token must differ: otherwise one
/// kind is accepted where the other is expected.
pub fn distinct_secrets(
  first_name: String,
  first: String,
  second_name: String,
  second: String,
) -> Result(Nil, String) {
  case first != "" && first == second {
    True -> Error(second_name <> ": must differ from " <> first_name)
    False -> Ok(Nil)
  }
}

/// The TLS mode of the database connection. DATABASE_SSL_MODE wins; without it
/// the `sslmode` of the URL decides, and production defaults to a verified
/// connection when the URL says nothing.
pub fn resolve_database_ssl(
  mode: Option(String),
  database_url: String,
  in_production: Bool,
) -> Result(Option(pog.Ssl), String) {
  case mode {
    Some("disable") -> Ok(Some(pog.SslDisabled))
    Some("require") -> Ok(Some(pog.SslUnverified))
    Some("verify-full") -> Ok(Some(pog.SslVerified))
    Some(other) ->
      Error(
        "DATABASE_SSL_MODE: expected disable | require | verify-full, got "
        <> other,
      )
    None ->
      case in_production && !string.contains(database_url, "sslmode=") {
        True -> Ok(Some(pog.SslVerified))
        False -> Ok(None)
      }
  }
}

/// Which payment adapter to build. Stripe needs both of its secrets at boot:
/// without the webhook secret no event can be verified. The mock, which
/// accepts anything, never runs in production.
pub fn resolve_payments(
  gateway: String,
  stripe_secret_key: String,
  stripe_webhook_secret: String,
  in_production: Bool,
) -> Result(payments_module.Config, String) {
  let stripe =
    StripeConfig(
      secret_key: stripe_secret_key,
      webhook_secret: stripe_webhook_secret,
    )
  use selected <- result.try(
    payments_module.select(gateway, stripe)
    |> result.map_error(fn(problem) { "PAYMENT_GATEWAY: " <> problem }),
  )
  case selected {
    payments_module.Mock if in_production ->
      Error("PAYMENT_GATEWAY: mock is not allowed when APP_ENV=production")
    payments_module.Mock -> Ok(selected)
    payments_module.Stripe(_) ->
      case stripe_secret_key, stripe_webhook_secret {
        "", _ ->
          Error("STRIPE_SECRET_KEY: required when PAYMENT_GATEWAY=stripe")
        _, "" ->
          Error("STRIPE_WEBHOOK_SECRET: required when PAYMENT_GATEWAY=stripe")
        _, _ -> Ok(selected)
      }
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
  required(name) |> result.try(validate_secret(name, _))
}

/// Signs what wisp signs (signed cookies). Random per boot when unset.
fn secret_key_base() -> Result(String, String) {
  case maybe("SECRET_KEY_BASE") {
    None -> Ok(wisp.random_string(64))
    Some(value) -> validate_secret("SECRET_KEY_BASE", value)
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

fn non_negative_int(name: String, default: Int) -> Result(Int, String) {
  case maybe(name) {
    None -> Ok(default)
    Some(raw) ->
      case int.parse(raw) {
        Ok(value) if value >= 0 -> Ok(value)
        _ -> Error(name <> ": must be zero or a positive integer, got " <> raw)
      }
  }
}

fn boolean(name: String, default: Bool) -> Result(Bool, String) {
  case maybe(name) |> option.map(string.lowercase) {
    None -> Ok(default)
    Some("true") | Some("1") -> Ok(True)
    Some("false") | Some("0") -> Ok(False)
    Some(other) -> Error(name <> ": expected true | false, got " <> other)
  }
}

/// A comma separated list of origins (`https://app.example.com`).
fn origins(
  name: String,
  default: List(String),
) -> Result(List(String), String) {
  case maybe(name) {
    None -> Ok(default)
    Some(raw) ->
      origin.parse_list(raw)
      |> result.map_error(fn(entry) {
        name <> ": expected origins (scheme://host[:port]), got " <> entry
      })
  }
}

fn trusted_proxies() -> Result(TrustedProxies, String) {
  client_ip.parse(optional("TRUSTED_PROXIES", ""))
  |> result.map_error(fn(problem) { "TRUSTED_PROXIES: " <> problem })
}

fn database_ssl(
  database_url: String,
  in_production: Bool,
) -> Result(Option(pog.Ssl), String) {
  resolve_database_ssl(maybe("DATABASE_SSL_MODE"), database_url, in_production)
}

/// valkyrie cannot speak TLS, so in production Redis at least asks for a
/// password (and belongs on a private network).
fn redis_password(in_production: Bool) -> Result(Option(String), String) {
  case maybe("REDIS_PASSWORD") {
    None if in_production ->
      Error("REDIS_PASSWORD: required when APP_ENV=production")
    password -> Ok(password)
  }
}

/// The public address of the service: the links sent by email start with it.
/// In production it is https, so a reset token never travels in clear.
fn base_url(in_production: Bool) -> Result(String, String) {
  let raw = optional("APP_BASE_URL", "http://localhost:3333")
  case origin.of(raw) {
    Error(Nil) -> Error("APP_BASE_URL: expected an http(s) URL, got " <> raw)
    Ok(_) ->
      case in_production && !string.starts_with(raw, "https://") {
        True -> Error("APP_BASE_URL: must be https when APP_ENV=production")
        False -> Ok(raw)
      }
  }
}

fn from_address() -> Result(String, String) {
  let raw = optional("EMAIL_FROM", "noreply@example.com")
  let unsafe =
    list.any(["\r", "\n", "\u{0}", " ", ",", "<", ">"], string.contains(raw, _))
  case unsafe, string.split(raw, "@") {
    False, [local, domain] if local != "" && domain != "" -> Ok(raw)
    _, _ -> Error("EMAIL_FROM: expected a plain email address")
  }
}

fn from_name() -> Result(String, String) {
  let raw = optional("EMAIL_FROM_NAME", "SaaS Boilerplate")
  let unsafe =
    list.any(["\r", "\n", "\u{0}", "<", ">", "\""], string.contains(raw, _))
  case unsafe {
    True -> Error("EMAIL_FROM_NAME: must not contain line breaks, quotes or <>")
    False -> Ok(raw)
  }
}

fn payments(in_production: Bool) -> Result(payments_module.Config, String) {
  resolve_payments(
    optional("PAYMENT_GATEWAY", "stripe"),
    optional("STRIPE_SECRET_KEY", ""),
    optional("STRIPE_WEBHOOK_SECRET", ""),
    in_production,
  )
}

fn environment() -> Result(String, String) {
  let environment = optional("APP_ENV", "dev")
  case list.contains(["dev", "test", production], environment) {
    True -> Ok(environment)
    False ->
      Error("APP_ENV: expected dev | test | production, got " <> environment)
  }
}

/// The OTLP exporters read OTEL_EXPORTER_OTLP_ENDPOINT themselves (default
/// http://localhost:4318); it is only validated here.
fn otlp_endpoint() -> Result(Nil, String) {
  case maybe("OTEL_EXPORTER_OTLP_ENDPOINT") {
    None -> Ok(Nil)
    Some(raw) ->
      case uri.parse(raw) {
        Ok(uri.Uri(scheme: Some("http"), host: Some(_), ..))
        | Ok(uri.Uri(scheme: Some("https"), host: Some(_), ..)) -> Ok(Nil)
        _ ->
          Error(
            "OTEL_EXPORTER_OTLP_ENDPOINT: expected an http(s) URL, got " <> raw,
          )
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
