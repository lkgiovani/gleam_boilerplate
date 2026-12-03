import gleam/int
import gleam/list
import gleam/option
import gleam/order
import gleam/result
import gleam/time/timestamp.{type Timestamp}
import modules/auth/domain/email_verification_token.{
  type EmailVerificationToken, EmailVerificationSnapshot,
}
import modules/auth/domain/errors
import modules/auth/domain/password_reset_token.{
  type PasswordResetToken, PasswordResetSnapshot,
}
import modules/auth/domain/refresh_token.{type RefreshToken}
import modules/auth/domain/refresh_token_repository.{
  type RefreshTokenRepository, RefreshTokenRepository,
}
import modules/auth/domain/token_blacklist.{type TokenBlacklist, TokenBlacklist}
import modules/auth/domain/verification_mailer.{
  type VerificationMailer, VerificationMailer,
}
import modules/auth/domain/verification_token_repository.{
  type VerificationTokenRepository, VerificationTokenRepository,
}
import support/table.{type Table}

pub fn refresh_token_repository(
  rows: Table(RefreshToken),
) -> RefreshTokenRepository {
  let save = fn(token) {
    table.put(rows, refresh_token.snapshot(token).id, token)
    Ok(Nil)
  }
  let revoke_where = fn(matches, at) {
    table.values(rows)
    |> list.filter(matches)
    |> list.each(fn(token) { save(refresh_token.revoke(token, at)) })
    Ok(Nil)
  }

  RefreshTokenRepository(
    add: save,
    save:,
    lock_by_token_hash: fn(hash) {
      table.values(rows)
      |> list.find(fn(token) {
        refresh_token.snapshot(token).token_hash == hash
      })
      |> result.replace_error(errors.refresh_token_storage_not_found())
    },
    revoke_family: fn(family_id, at) {
      revoke_where(
        fn(token) { refresh_token.family_id(token) == family_id },
        at,
      )
    },
    revoke_all_for_user: fn(user_id, at) {
      revoke_where(fn(token) { refresh_token.user_id(token) == user_id }, at)
    },
    purge_expired: fn(before) {
      let expired =
        table.values(rows)
        |> list.filter(fn(token) {
          is_before(refresh_token.snapshot(token).expires_at, before)
        })
      list.each(expired, fn(token) {
        table.delete(rows, refresh_token.snapshot(token).id)
      })
      Ok(list.length(expired))
    },
  )
}

fn is_before(at: Timestamp, limit: Timestamp) -> Bool {
  timestamp.compare(at, limit) == order.Lt
}

pub type VerificationTables {
  VerificationTables(
    email: Table(EmailVerificationToken),
    reset: Table(PasswordResetToken),
  )
}

pub fn verification_token_repository(
  tables: VerificationTables,
) -> VerificationTokenRepository {
  let save_email = fn(token) {
    table.put(
      tables.email,
      email_verification_token.snapshot(token).token_hash,
      token,
    )
    Ok(Nil)
  }
  let save_reset = fn(token) {
    table.put(
      tables.reset,
      password_reset_token.snapshot(token).token_hash,
      token,
    )
    Ok(Nil)
  }

  VerificationTokenRepository(
    add_email_token: fn(token) {
      let id = table.next_id(tables.email)
      email_verification_token.restore(
        EmailVerificationSnapshot(
          ..email_verification_token.snapshot(token),
          id:,
        ),
      )
      |> save_email
    },
    lock_email_token: fn(hash) {
      table.get(tables.email, hash)
      |> result.replace_error(errors.email_verification_token_not_found())
    },
    save_email_token: save_email,
    invalidate_email_tokens: fn(user_id, _at) {
      table.values(tables.email)
      |> list.filter(fn(token) {
        email_verification_token.user_id(token) == user_id
      })
      |> list.each(fn(token) {
        let _ =
          save_email(email_verification_token.restore(
            EmailVerificationSnapshot(
              ..email_verification_token.snapshot(token),
              used: True,
            ),
          ))
        Nil
      })
      Ok(Nil)
    },
    add_password_reset_token: fn(token) {
      let id = table.next_id(tables.reset)
      password_reset_token.restore(
        PasswordResetSnapshot(..password_reset_token.snapshot(token), id:),
      )
      |> save_reset
    },
    lock_password_reset_token: fn(hash) {
      table.get(tables.reset, hash)
      |> result.replace_error(errors.password_reset_token_not_found())
    },
    save_password_reset_token: save_reset,
    invalidate_password_reset_tokens: fn(user_id, at) {
      table.values(tables.reset)
      |> list.filter(fn(token) {
        password_reset_token.user_id(token) == user_id
        && !password_reset_token.snapshot(token).used
      })
      |> list.each(fn(token) {
        let _ =
          save_reset(password_reset_token.restore(
            PasswordResetSnapshot(
              ..password_reset_token.snapshot(token),
              used: True,
              used_at: option.Some(at),
            ),
          ))
        Nil
      })
      Ok(Nil)
    },
    purge_expired: fn(before) {
      let emails =
        table.values(tables.email)
        |> list.filter(fn(token) {
          is_before(email_verification_token.snapshot(token).expires_at, before)
        })
      let resets =
        table.values(tables.reset)
        |> list.filter(fn(token) {
          is_before(password_reset_token.snapshot(token).expires_at, before)
        })
      list.each(emails, fn(token) {
        table.delete(
          tables.email,
          email_verification_token.snapshot(token).token_hash,
        )
      })
      list.each(resets, fn(token) {
        table.delete(
          tables.reset,
          password_reset_token.snapshot(token).token_hash,
        )
      })
      Ok(list.length(emails) + list.length(resets))
    },
  )
}

pub fn token_blacklist(revoked: Table(Int)) -> TokenBlacklist {
  TokenBlacklist(
    revoke: fn(token_id, ttl_seconds) {
      table.put(revoked, token_id, ttl_seconds)
      Ok(Nil)
    },
    is_revoked: fn(token_id) { Ok(result.is_ok(table.get(revoked, token_id))) },
  )
}

pub type SentEmail {
  SentEmail(kind: String, to: String, token: String)
}

pub fn mailer(outbox: Table(SentEmail)) -> VerificationMailer {
  let keep = fn(kind) {
    fn(to: verification_mailer.Recipient, token) {
      table.put(
        outbox,
        int.to_string(table.next_id(outbox)),
        SentEmail(kind:, to: to.email, token:),
      )
      Ok(Nil)
    }
  }
  VerificationMailer(
    send_email_confirmation: keep("confirmation"),
    send_password_reset: keep("reset_password"),
  )
}

pub fn last_token(
  outbox: Table(SentEmail),
  kind: String,
  to: String,
) -> String {
  let assert Ok(email) =
    table.values(outbox)
    |> list.filter(fn(email) { email.kind == kind && email.to == to })
    |> list.last
  email.token
}
