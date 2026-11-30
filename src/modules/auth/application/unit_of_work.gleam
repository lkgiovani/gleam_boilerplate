import modules/auth/domain/refresh_token_repository.{type RefreshTokenRepository}
import modules/auth/domain/verification_token_repository.{
  type VerificationTokenRepository,
}
import modules/users/contract/accounts.{type Accounts}
import shared/domain/error.{type AppError}

pub type Stores {
  Stores(
    accounts: Accounts,
    refresh_tokens: RefreshTokenRepository,
    verifications: VerificationTokenRepository,
  )
}

pub type UnitOfWork(a) =
  fn(fn(Stores) -> Result(a, AppError)) -> Result(a, AppError)
