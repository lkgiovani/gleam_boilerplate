import app/config
import gleam/option.{None, Some}
import gleam/string
import modules/payments/container as payments
import pog

const strong = "Zq8vN3kLx1Wm7Rt5Yp2Hs9Dc4Fg6Jb0QeTuAoIn"

pub fn secrets_must_be_long_and_not_placeholders_test() {
  assert config.validate_secret("JWT_ACCESS_SECRET", strong) == Ok(strong)
  let assert Error(short) = config.validate_secret("JWT_ACCESS_SECRET", "abc")
  assert string.contains(short, "32 bytes")
  let assert Error(_) =
    config.validate_secret(
      "JWT_ACCESS_SECRET",
      "change-me-access-secret-at-least-32-chars",
    )
  let assert Error(_) =
    config.validate_secret("JWT_ACCESS_SECRET", string.repeat("a", 40))
}

pub fn the_two_jwt_secrets_must_differ_test() {
  let assert Error(_) =
    config.distinct_secrets(
      "JWT_ACCESS_SECRET",
      strong,
      "JWT_REFRESH_SECRET",
      strong,
    )
  assert config.distinct_secrets(
      "JWT_ACCESS_SECRET",
      strong,
      "JWT_REFRESH_SECRET",
      strong <> "x",
    )
    == Ok(Nil)
}

pub fn stripe_needs_both_secrets_and_the_mock_is_refused_in_production_test() {
  let assert Error(_) = config.resolve_payments("stripe", "", "whsec_1", False)
  let assert Error(_) = config.resolve_payments("stripe", "sk_1", "", False)
  let assert Ok(payments.Stripe(_)) =
    config.resolve_payments("stripe", "sk_1", "whsec_1", True)
  assert config.resolve_payments("mock", "", "", False) == Ok(payments.Mock)
  let assert Error(problem) = config.resolve_payments("mock", "", "", True)
  assert string.contains(problem, "production")
}

pub fn production_verifies_the_database_certificate_by_default_test() {
  let url = "postgres://u:p@db:5432/app"
  assert config.resolve_database_ssl(None, url, True)
    == Ok(Some(pog.SslVerified))
  assert config.resolve_database_ssl(None, url, False) == Ok(None)
  assert config.resolve_database_ssl(None, url <> "?sslmode=require", True)
    == Ok(None)
  assert config.resolve_database_ssl(Some("disable"), url, True)
    == Ok(Some(pog.SslDisabled))
  let assert Error(_) = config.resolve_database_ssl(Some("maybe"), url, False)
}
