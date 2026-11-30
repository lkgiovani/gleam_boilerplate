import gleam/result
import modules/auth/domain/errors
import modules/security/contract/security.{type BlockChecker}
import shared/domain/error.{type AppError}

pub fn ensure_not_blocked(
  blocks: BlockChecker,
  user_id: Int,
) -> Result(Nil, AppError) {
  use status <- result.try(blocks.is_blocked(user_id))
  case status.blocked {
    True -> Error(errors.account_blocked(status.reason))
    False -> Ok(Nil)
  }
}
