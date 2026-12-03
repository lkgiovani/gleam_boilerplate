import gleam/dynamic/decode.{type Decoder}
import gleam/float
import gleam/json
import gleam/result
import gleam/time/timestamp
import modules/auth/domain/token_provider.{type TokenProvider, TokenProvider}
import modules/auth/domain/tokens.{
  type IssuedTokens, type RefreshClaims, type TokenClaims, type TokenIdentity,
  IssuedTokens, RefreshClaims, TokenClaims,
}
import modules/auth/infra/providers/jwt

pub type JwtConfig {
  JwtConfig(
    access_secret: String,
    refresh_secret: String,
    access_expiry_minutes: Int,
    refresh_expiry_days: Int,
    issuer: String,
  )
}

pub fn new(config: JwtConfig) -> TokenProvider {
  TokenProvider(
    issue: issue(config, _),
    validate_access_token: fn(token) {
      verify(token, config.access_secret, config, access_claims())
    },
    validate_refresh_token: fn(token) {
      verify(token, config.refresh_secret, config, refresh_claims())
    },
  )
}

fn issue(config: JwtConfig, identity: TokenIdentity) -> IssuedTokens {
  let now = unix_now()
  let access_lifetime = config.access_expiry_minutes * 60
  let refresh_expires_at = now + config.refresh_expiry_days * 24 * 60 * 60
  let refresh_token_id = tokens.new_id()
  let registered = [
    #("iat", json.int(now)),
    #("nbf", json.int(now)),
    #("iss", json.string(config.issuer)),
  ]

  let access_token =
    jwt.sign(
      [
        #("user_id", json.int(identity.user_id)),
        #("email", json.string(identity.email)),
        #("admin", json.bool(identity.admin)),
        #("email_verified", json.bool(identity.email_verified)),
        #("ver", json.int(identity.token_version)),
        #("exp", json.int(now + access_lifetime)),
        #("jti", json.string(tokens.new_id())),
        ..registered
      ],
      config.access_secret,
    )

  let refresh_token =
    jwt.sign(
      [
        #("user_id", json.int(identity.user_id)),
        #("exp", json.int(refresh_expires_at)),
        #("jti", json.string(refresh_token_id)),
        ..registered
      ],
      config.refresh_secret,
    )

  IssuedTokens(
    access_token:,
    access_expires_in_seconds: access_lifetime,
    refresh_token:,
    refresh_token_id:,
    refresh_expires_at: timestamp.from_unix_seconds(refresh_expires_at),
  )
}

fn verify(
  token: String,
  secret: String,
  config: JwtConfig,
  claims: Decoder(a),
) -> Result(a, Nil) {
  jwt.verify(token, secret:, issuer: config.issuer, now: unix_now(), claims:)
  |> result.replace_error(Nil)
}

fn access_claims() -> Decoder(TokenClaims) {
  use user_id <- decode.field("user_id", decode.int)
  use email <- decode.field("email", decode.string)
  use admin <- decode.field("admin", decode.bool)
  use email_verified <- decode.field("email_verified", decode.bool)
  use token_version <- decode.field("ver", decode.int)
  use token_id <- decode.field("jti", decode.string)
  use expires_at <- decode.field("exp", jwt.numeric_date())
  decode.success(TokenClaims(
    user_id:,
    email:,
    admin:,
    email_verified:,
    token_version:,
    token_id:,
    expires_at: timestamp.from_unix_seconds(expires_at),
  ))
}

fn refresh_claims() -> Decoder(RefreshClaims) {
  use user_id <- decode.field("user_id", decode.int)
  use token_id <- decode.field("jti", decode.string)
  decode.success(RefreshClaims(user_id:, token_id:))
}

fn unix_now() -> Int {
  timestamp.system_time() |> timestamp.to_unix_seconds |> float.truncate
}
