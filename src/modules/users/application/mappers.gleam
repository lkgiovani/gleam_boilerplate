import modules/users/application/dto.{type UserOutput, UserOutput}
import modules/users/contract/accounts.{type Account, Account}
import modules/users/domain/user.{type User}

pub fn to_account(account_user: User) -> Account {
  let s = user.snapshot(account_user)
  Account(
    id: s.id,
    name: s.name,
    email: s.email,
    img_url: s.img_url,
    admin: s.admin,
    active: s.active,
    email_verified: s.email_verified,
    source: s.source,
    metadata: s.metadata,
    last_access: s.last_access,
    token_version: s.token_version,
    created_at: s.created_at,
    updated_at: s.updated_at,
  )
}

pub fn to_user_output(u: User) -> UserOutput {
  UserOutput(id: user.id(u), name: user.name(u), email: user.email(u))
}
