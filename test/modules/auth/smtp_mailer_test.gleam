import gleam/option.{None}
import gleam/string
import modules/auth/domain/verification_mailer.{Recipient}
import modules/auth/infra/providers/smtp_verification_mailer.{
  type SmtpConfig, SmtpConfig,
}

fn config() -> SmtpConfig {
  // Nothing listens there: a refused address never gets as far as connecting.
  SmtpConfig(
    host: "127.0.0.1",
    port: 1,
    user: None,
    password: None,
    from_address: "noreply@example.com",
    from_name: "Service",
    base_url: "http://localhost:3333",
    require_tls: True,
    timeout_ms: 500,
  )
}

pub fn the_mailer_refuses_addresses_that_could_inject_headers_test() {
  let mailer = smtp_verification_mailer.new(config())
  let refused = fn(email) {
    let assert Error(reason) =
      mailer.send_email_confirmation(Recipient(name: "Ana", email:), "token")
    string.starts_with(reason, "refused")
  }
  assert refused("ana@example.com\r\nBcc: victim@example.com")
  assert refused("ana@example.com, victim@example.com")
  assert refused("Ana <ana@example.com>")
  assert refused("ana@example.com\u{0}")
}
