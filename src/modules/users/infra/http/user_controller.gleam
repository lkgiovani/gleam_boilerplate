import modules/users/application/dto.{
  type CreateUserInput, type GetMeInput, type GetUserInput, type ProfileOutput,
  type UpdateMeInput, type UserOutput, CreateUserInput, GetMeInput, GetUserInput,
  UpdateMeInput,
}
import modules/users/infra/http/user_presenter as presenter
import modules/users/infra/http/user_schemas as schemas
import shared/domain/error.{type AppError}
import shared/infra/http/auth.{type Principal}
import shared/infra/http/request
import shared/infra/http/response
import wisp.{type Request, type Response}

pub type UserController {
  UserController(
    create_user: fn(CreateUserInput) -> Result(UserOutput, AppError),
    get_user: fn(GetUserInput) -> Result(UserOutput, AppError),
    get_me: fn(GetMeInput) -> Result(ProfileOutput, AppError),
    update_me: fn(UpdateMeInput) -> Result(ProfileOutput, AppError),
  )
}

pub fn get_me(controller: UserController, principal: Principal) -> Response {
  controller.get_me(GetMeInput(user_id: principal.user_id))
  |> response.respond(200, presenter.profile)
}

pub fn update_me(
  controller: UserController,
  req: Request,
  principal: Principal,
) -> Response {
  use body <- request.require_json(req, schemas.update_me_body())
  controller.update_me(UpdateMeInput(
    user_id: principal.user_id,
    name: body.name,
    img_url: body.img_url,
  ))
  |> response.respond(200, presenter.profile)
}

pub fn create(controller: UserController, req: Request) -> Response {
  use body <- request.require_json(req, schemas.create_user_body())
  controller.create_user(CreateUserInput(name: body.name, email: body.email))
  |> response.respond(201, presenter.user_summary)
}

pub fn get_by_id(controller: UserController, raw_id: String) -> Response {
  use id <- request.require(request.positive_int_param("id", raw_id))
  controller.get_user(GetUserInput(id:))
  |> response.respond(200, presenter.user_summary)
}
