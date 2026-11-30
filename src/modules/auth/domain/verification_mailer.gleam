pub type Recipient {
  Recipient(name: String, email: String)
}

pub type VerificationMailer {
  VerificationMailer(
    send_email_confirmation: fn(Recipient, String) -> Result(Nil, String),
    send_password_reset: fn(Recipient, String) -> Result(Nil, String),
  )
}
