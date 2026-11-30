import gleam/option.{type Option, None, Some}
import gleam/time/timestamp.{type Timestamp}
import modules/auth/domain/errors
import modules/auth/domain/tokens
import shared/domain/error.{type AppError}

pub const unknown_device = "unknown"

pub type RefreshTokenSnapshot {
  RefreshTokenSnapshot(
    id: String,
    user_id: Int,
    user_email: String,
    device_id: String,
    jti: String,
    family_id: String,
    token_hash: String,
    expires_at: Timestamp,
    created_at: Timestamp,
    used: Bool,
    used_at: Option(Timestamp),
    rotated_from: Option(String),
    revoked_at: Option(Timestamp),
    user_agent: Option(String),
    ip_address: Option(String),
  )
}

pub type RefreshTokenParams {
  RefreshTokenParams(
    user_id: Int,
    user_email: String,
    device_id: String,
    jti: String,
    raw_token: String,
    expires_at: Timestamp,
    user_agent: String,
    ip_address: String,
  )
}

pub opaque type RefreshToken {
  RefreshToken(state: RefreshTokenSnapshot)
}

pub fn issue(params: RefreshTokenParams, now: Timestamp) -> RefreshToken {
  create(params, tokens.new_id(), None, now)
}

pub fn successor(
  token: RefreshToken,
  params: RefreshTokenParams,
  now: Timestamp,
) -> RefreshToken {
  let device_id = case params.device_id {
    "" | "unknown" -> token.state.device_id
    device_id -> device_id
  }
  create(
    RefreshTokenParams(..params, device_id:),
    token.state.family_id,
    Some(token.state.id),
    now,
  )
}

fn create(
  params: RefreshTokenParams,
  family_id: String,
  rotated_from: Option(String),
  now: Timestamp,
) -> RefreshToken {
  RefreshToken(RefreshTokenSnapshot(
    id: tokens.new_id(),
    user_id: params.user_id,
    user_email: params.user_email,
    device_id: case params.device_id {
      "" -> unknown_device
      device_id -> device_id
    },
    jti: params.jti,
    family_id:,
    token_hash: tokens.hash_token(params.raw_token),
    expires_at: params.expires_at,
    created_at: now,
    used: False,
    used_at: None,
    rotated_from:,
    revoked_at: None,
    user_agent: none_if_empty(params.user_agent),
    ip_address: none_if_empty(params.ip_address),
  ))
}

pub fn restore(snapshot: RefreshTokenSnapshot) -> RefreshToken {
  RefreshToken(snapshot)
}

pub fn snapshot(token: RefreshToken) -> RefreshTokenSnapshot {
  token.state
}

pub fn user_id(token: RefreshToken) -> Int {
  token.state.user_id
}

pub fn family_id(token: RefreshToken) -> String {
  token.state.family_id
}

pub fn is_revoked(token: RefreshToken) -> Bool {
  option.is_some(token.state.revoked_at)
}

pub fn replay_detected(token: RefreshToken) -> Bool {
  token.state.used && !is_revoked(token)
}

pub fn consume(
  token: RefreshToken,
  now: Timestamp,
) -> Result(RefreshToken, AppError) {
  case is_revoked(token), token.state.used {
    True, _ -> Error(errors.refresh_token_revoked())
    False, True -> Error(errors.token_reuse_detected())
    False, False ->
      Ok(RefreshToken(
        RefreshTokenSnapshot(..token.state, used: True, used_at: Some(now)),
      ))
  }
}

pub fn revoke(token: RefreshToken, at: Timestamp) -> RefreshToken {
  case token.state.revoked_at {
    Some(_) -> token
    None ->
      RefreshToken(RefreshTokenSnapshot(..token.state, revoked_at: Some(at)))
  }
}

fn none_if_empty(value: String) -> Option(String) {
  case value {
    "" -> None
    value -> Some(value)
  }
}
