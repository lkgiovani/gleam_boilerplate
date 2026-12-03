import gleam/time/timestamp.{type Timestamp}
import modules/users/contract/accounts.{type Account}

pub type ClientInfo {
  ClientInfo(device_id: String, user_agent: String, ip_address: String)
}

pub type TokensOutput {
  TokensOutput(access_token: String, refresh_token: String, expires_in: Int)
}

pub type SessionOutput {
  SessionOutput(account: Account, tokens: TokensOutput)
}

/// What a registration ends in: a session, or (when the email must be
/// confirmed first) nothing but the confirmation email.
pub type RegisterOutput {
  SessionOpened(SessionOutput)
  VerificationPending
}

pub type RegisterInput {
  RegisterInput(
    name: String,
    email: String,
    password: String,
    client: ClientInfo,
  )
}

pub type LoginInput {
  LoginInput(email: String, password: String, client: ClientInfo)
}

pub type RefreshTokenInput {
  RefreshTokenInput(refresh_token: String, client: ClientInfo)
}

pub type LogoutInput {
  LogoutInput(user_id: Int, token_id: String, token_expires_at: Timestamp)
}

pub type ConfirmEmailInput {
  ConfirmEmailInput(token: String)
}

pub type ForgotPasswordInput {
  ForgotPasswordInput(email: String)
}

pub type ResendVerificationInput {
  ResendVerificationInput(email: String)
}

pub type ResetPasswordInput {
  ResetPasswordInput(token: String, new_password: String)
}

pub type ChangePasswordInput {
  ChangePasswordInput(
    user_id: Int,
    current_password: String,
    new_password: String,
  )
}

pub type AuthenticateInput {
  AuthenticateInput(access_token: String)
}
