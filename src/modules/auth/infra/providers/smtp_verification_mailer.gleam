import gleam/erlang/process
import gleam/option.{type Option}
import gleam/string
import gleam/uri
import houdini
import modules/auth/domain/verification_mailer.{
  type Recipient, type VerificationMailer, VerificationMailer,
}

pub type SmtpConfig {
  SmtpConfig(
    host: String,
    port: Int,
    user: Option(String),
    password: Option(String),
    from_address: String,
    from_name: String,
    base_url: String,
    /// Refuse to send unless the session is encrypted and the certificate of
    /// the relay verifies.
    require_tls: Bool,
    timeout_ms: Int,
  )
}

@external(erlang, "auth_smtp_ffi", "send")
fn send(
  host: String,
  port: Int,
  user: Option(String),
  password: Option(String),
  from_address: String,
  from_name: String,
  to: String,
  subject: String,
  html: String,
  require_tls: Bool,
  timeout_ms: Int,
) -> Result(Nil, String)

/// The links carry the token in the URL fragment, which browsers send to no
/// server: it stays out of access logs, proxies and `Referer` headers. The
/// page behind each link reads it and submits it with a POST.
pub fn new(config: SmtpConfig) -> VerificationMailer {
  VerificationMailer(
    send_email_confirmation: fn(to: Recipient, token) {
      deliver(
        config,
        to,
        "Confirm your email",
        confirmation(link(config, "/auth/confirm-email", token)),
      )
    },
    send_password_reset: fn(to: Recipient, token) {
      deliver(
        config,
        to,
        "Reset your password",
        reset_password(link(config, "/auth/reset-password", token)),
      )
    },
  )
}

/// Sends in a process of its own and answers at once. The request no longer
/// waits for the SMTP relay, so how long it takes does not tell whether an
/// email was sent. Failures are only logged.
pub fn in_background(
  mailer: VerificationMailer,
  log_warning: fn(String) -> Nil,
) -> VerificationMailer {
  let detach = fn(what: String, send: fn() -> Result(Nil, String)) {
    process.spawn_unlinked(fn() {
      case send() {
        Ok(Nil) -> Nil
        Error(reason) ->
          log_warning("failed to send " <> what <> " err=" <> reason)
      }
    })
    Ok(Nil)
  }
  VerificationMailer(
    send_email_confirmation: fn(to, token) {
      detach("verification email", fn() {
        mailer.send_email_confirmation(to, token)
      })
    },
    send_password_reset: fn(to, token) {
      detach("reset email", fn() { mailer.send_password_reset(to, token) })
    },
  )
}

fn deliver(
  config: SmtpConfig,
  to: Recipient,
  subject: String,
  html: String,
) -> Result(Nil, String) {
  send(
    config.host,
    config.port,
    config.user,
    config.password,
    config.from_address,
    config.from_name,
    to.email,
    subject,
    html,
    config.require_tls,
    config.timeout_ms,
  )
}

fn link(config: SmtpConfig, path: String, token: String) -> String {
  let base = case string.ends_with(config.base_url, "/") {
    True -> string.drop_end(config.base_url, 1)
    False -> config.base_url
  }
  base <> path <> "#token=" <> uri.percent_encode(token)
}

// The bodies carry no text chosen by the user: anyone can register someone
// else's address, and the name they typed would reach that mailbox under this
// service's sender.

fn confirmation(confirm_url: String) -> String {
  "<!DOCTYPE html>
<html>
<body>
<h1>Confirm your email</h1>
<p>Hi,</p>
<p>Please confirm your email address by clicking the link below:</p>
<p><a href=\"" <> houdini.escape(confirm_url) <> "\">Confirm Email</a></p>
<p>This link expires in 24 hours. If you did not create an account, ignore this email.</p>
</body>
</html>
"
}

fn reset_password(reset_url: String) -> String {
  "<!DOCTYPE html>
<html>
<body>
<h1>Reset your password</h1>
<p>Hi,</p>
<p>You requested a password reset. Click below to set a new password:</p>
<p><a href=\"" <> houdini.escape(reset_url) <> "\">Reset Password</a></p>
<p>This link expires in 1 hour. If you did not request this, ignore this email.</p>
</body>
</html>
"
}
