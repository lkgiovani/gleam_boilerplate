import gleam/option.{Some}
import gleam/string
import gleam/time/duration
import gleam/time/timestamp
import modules/auth/domain/email_verification_token
import modules/auth/domain/password_reset_token
import modules/auth/domain/refresh_token.{RefreshTokenParams}
import modules/auth/domain/tokens

fn params(device_id: String) -> refresh_token.RefreshTokenParams {
  RefreshTokenParams(
    user_id: 1,
    user_email: "ana@example.com",
    device_id:,
    jti: tokens.new_id(),
    raw_token: "raw-" <> tokens.new_id(),
    expires_at: timestamp.add(timestamp.system_time(), duration.hours(1)),
    user_agent: "",
    ip_address: "",
  )
}

pub fn a_refresh_token_can_be_exchanged_once_test() {
  let now = timestamp.system_time()
  let token = refresh_token.issue(params("phone"), now)

  let assert Ok(used) = refresh_token.consume(token, now)
  assert refresh_token.replay_detected(used)
  let assert Error(err) = refresh_token.consume(used, now)
  assert err.message == "token reuse detected"
}

pub fn a_revoked_token_is_not_a_replay_test() {
  let now = timestamp.system_time()
  let assert Ok(used) =
    refresh_token.issue(params("phone"), now) |> refresh_token.consume(now)
  let revoked = refresh_token.revoke(used, now)

  assert !refresh_token.replay_detected(revoked)
  let assert Error(err) = refresh_token.consume(revoked, now)
  assert err.message == "refresh token has been revoked"
}

pub fn the_successor_stays_in_the_family_test() {
  let now = timestamp.system_time()
  let first = refresh_token.issue(params("phone"), now)
  let next = refresh_token.successor(first, params(""), now)

  assert refresh_token.family_id(next) == refresh_token.family_id(first)
  assert refresh_token.snapshot(next).rotated_from
    == Some(refresh_token.snapshot(first).id)
  assert refresh_token.snapshot(next).device_id == "phone"
}

pub fn only_the_hash_of_the_raw_token_is_kept_test() {
  let p = params("")
  let token = refresh_token.issue(p, timestamp.system_time())

  assert refresh_token.snapshot(token).token_hash
    == tokens.hash_token(p.raw_token)
  assert refresh_token.snapshot(token).device_id == refresh_token.unknown_device
}

pub fn ids_are_uuid_v4_test() {
  let id = tokens.new_id()
  let assert [a, b, c, d, e] = string.split(id, "-")

  assert #(
      string.length(a),
      string.length(b),
      string.length(c),
      string.length(d),
      string.length(e),
    )
    == #(8, 4, 4, 4, 12)
  assert string.starts_with(c, "4")
  assert tokens.new_id() != id
}

pub fn single_use_tokens_expire_test() {
  let created = timestamp.system_time()
  let token = email_verification_token.create(1, "a@b.com", "t", created)

  let in_25_hours = timestamp.add(created, duration.hours(25))
  let assert Error(err) = email_verification_token.consume(token, in_25_hours)
  assert err.message == "Token has expired"

  let assert Ok(used) = email_verification_token.consume(token, created)
  let assert Error(err) = email_verification_token.consume(used, created)
  assert err.message == "Token already used"
}

pub fn password_reset_tokens_last_one_hour_test() {
  let created = timestamp.system_time()
  let token = password_reset_token.create(1, "a@b.com", "t", created)

  let assert Ok(_) =
    password_reset_token.consume(
      token,
      timestamp.add(created, duration.minutes(59)),
    )
  let assert Error(_) =
    password_reset_token.consume(
      token,
      timestamp.add(created, duration.minutes(61)),
    )
}
