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
) -> Result(Nil, String)

pub fn new(config: SmtpConfig) -> VerificationMailer {
  VerificationMailer(
    send_email_confirmation: fn(to: Recipient, token) {
      deliver(
        config,
        to,
        "Confirm your email",
        confirmation(to.name, link(config, "/auth/confirm-email", token)),
      )
    },
    send_password_reset: fn(to: Recipient, token) {
      deliver(
        config,
        to,
        "Reset your password",
        reset_password(to.name, link(config, "/auth/reset-password", token)),
      )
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
  )
}

fn link(config: SmtpConfig, path: String, token: String) -> String {
  let base = case string.ends_with(config.base_url, "/") {
    True -> string.drop_end(config.base_url, 1)
    False -> config.base_url
  }
  base <> path <> "?token=" <> uri.percent_encode(token)
}

fn confirmation(name: String, confirm_url: String) -> String {
  "<!DOCTYPE html>
<html>
<body>
<h1>Confirm your email</h1>
<p>Hi " <> houdini.escape(name) <> ",</p>
<p>Please confirm your email address by clicking the link below:</p>
<p><a href=\"" <> houdini.escape(confirm_url) <> "\">Confirm Email</a></p>
<p>This link expires in 24 hours.</p>
</body>
</html>
"
}

fn reset_password(name: String, reset_url: String) -> String {
  "<!DOCTYPE html>
<html>
<body>
<h1>Reset your password</h1>
<p>Hi " <> houdini.escape(name) <> ",</p>
<p>You requested a password reset. Click below to set a new password:</p>
<p><a href=\"" <> houdini.escape(reset_url) <> "\">Reset Password</a></p>
<p>This link expires in 1 hour. If you did not request this, ignore this email.</p>
</body>
</html>
"
}
