import gleam/json
import modules/security/application/dto.{type UnblockUserInput, UnblockUserInput}
import shared/domain/error.{type AppError}
import shared/infra/http/auth.{type Principal}
import shared/infra/http/request
import shared/infra/http/response
import wisp.{type Response}

pub type SecurityController {
  SecurityController(
    unblock_user: fn(UnblockUserInput) -> Result(Nil, AppError),
  )
}

pub fn unblock_user(
  controller: SecurityController,
  raw_id: String,
  principal: Principal,
) -> Response {
  use user_id <- request.require(request.positive_int_param("id", raw_id))
  controller.unblock_user(UnblockUserInput(
    user_id:,
    unblocked_by: principal.user_id,
  ))
  |> response.respond(200, fn(_) {
    json.object([#("message", json.string("user unblocked"))])
  })
}
