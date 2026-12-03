import gleam/list
import gleam/option.{None, Some}
import gleam/string
import gleam/time/timestamp
import modules/users/domain/user.{ProfileChanges, UserSnapshot}
import shared/domain/error

pub fn create_requires_name_and_email_test() {
  let assert Error(err) = user.create("", "ana@example.com")
  assert err.code == error.InvalidArgument
  assert err.message == "Name and email are required"

  let assert Error(_) = user.create("Ana", "")
}

pub fn a_new_user_is_active_unverified_and_without_credentials_test() {
  let assert Ok(ana) = user.create("Ana", "ana@example.com")
  let s = user.snapshot(ana)

  assert s.active
  assert !s.admin
  assert !s.email_verified
  assert s.password_hash == None
  assert s.source == user.source_local
}

pub fn update_profile_keeps_fields_that_were_not_sent_test() {
  let assert Ok(ana) = user.create("Ana", "ana@example.com")
  let assert Ok(ana) =
    user.update_profile(
      ana,
      ProfileChanges(name: None, img_url: Some("https://cdn.example.com/a.png")),
    )

  assert user.name(ana) == "Ana"
  assert user.snapshot(ana).img_url == Some("https://cdn.example.com/a.png")
}

pub fn a_profile_picture_must_be_an_https_url_test() {
  let assert Ok(ana) = user.create("Ana", "ana@example.com")
  let picture = fn(url) {
    user.update_profile(ana, ProfileChanges(name: None, img_url: Some(url)))
  }
  let assert Error(_) = picture("javascript:alert(1)")
  let assert Error(_) = picture("http://example.com/a.png")
  let assert Error(_) = picture("data:image/png;base64,AAAA")
  let assert Error(_) = picture("https://example.com/a\".png")
  let assert Error(_) = picture("https:///a.png")
  let assert Ok(_) = picture("https://example.com/a.png")
}

pub fn emails_are_normalized_and_validated_test() {
  assert user.validate_email("  Ana@Example.COM ") == Ok("ana@example.com")
  let invalid = [
    "",
    "ana",
    "ana@",
    "@example.com",
    "ana@example",
    "ana@@example.com",
    "a b@example.com",
    "ana@example.com\r\nBcc: x@evil.com",
    "ana@example.com,x@evil.com",
    "<ana@example.com>",
    "ana@exa_mple.com",
    ".ana@example.com",
    "ana..b@example.com",
    "ana@-example.com",
    "ana\u{0}@example.com",
    string.repeat("a", 65) <> "@example.com",
  ]
  list.each(invalid, fn(email) {
    let assert Error(_) = user.validate_email(email)
  })
}

pub fn names_are_trimmed_and_bounded_test() {
  let assert Ok(ana) = user.create("  Ana  ", "ana@example.com")
  assert user.name(ana) == "Ana"
  let assert Error(_) = user.create(string.repeat("a", 101), "ana@example.com")
  let assert Error(_) = user.create("Ana\r\nBcc", "ana@example.com")
}

pub fn passwords_are_bounded_test() {
  let assert Error(_) = user.validate_password("short")
  let assert Error(_) = user.validate_password(string.repeat("a", 257))
  let assert Ok(Nil) = user.validate_password(string.repeat("a", 256))
}

pub fn a_password_change_ends_the_sessions_test() {
  let assert Ok(ana) = user.create("Ana", "ana@example.com")
  let version = user.snapshot(ana).token_version
  assert user.snapshot(user.change_password_hash(ana, "h")).token_version
    == version + 1
  assert user.snapshot(user.set_password_hash(ana, "h")).token_version
    == version
}

pub fn update_profile_rejects_nothing_to_change_and_empty_name_test() {
  let assert Ok(ana) = user.create("Ana", "ana@example.com")

  let assert Error(err) =
    user.update_profile(ana, ProfileChanges(name: None, img_url: None))
  assert err.message == "No fields to update"

  let assert Error(err) =
    user.update_profile(ana, ProfileChanges(name: Some(""), img_url: None))
  assert err.message == "Name cannot be empty"
}

pub fn disabled_accounts_cannot_sign_in_test() {
  let assert Ok(ana) = user.create("Ana", "ana@example.com")
  let disabled = user.restore(UserSnapshot(..user.snapshot(ana), active: False))

  assert user.ensure_can_sign_in(ana) == Ok(Nil)
  let assert Error(err) = user.ensure_can_sign_in(disabled)
  assert err.code == error.Unauthenticated
}

pub fn password_policy_test() {
  let assert Error(err) = user.validate_password("1234567")
  assert err.message == "Password must be at least 8 characters"
  assert user.validate_password("12345678") == Ok(Nil)
}

pub fn behaviors_return_a_new_user_test() {
  let assert Ok(ana) = user.create("Ana", "ana@example.com")
  let now = timestamp.system_time()
  let changed = ana |> user.verify_email |> user.record_access(now)

  assert user.snapshot(changed).email_verified
  assert user.snapshot(changed).last_access == Some(now)
  assert !user.snapshot(ana).email_verified
}
