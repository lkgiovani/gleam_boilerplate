import gleam/bool
import gleam/result
import gleam/string
import modules/plans/application/dto.{
  type HandleWebhookInput, HandleWebhookInput,
}
import modules/plans/contract/payment_gateway.{type WebhookParser}
import modules/plans/domain/errors
import shared/domain/error.{type AppError}
import shared/infra/http/request
import shared/infra/http/response
import wisp.{type Request, type Response}

/// Receives POST /api/webhooks/:gateway. Only the active gateway is served; any
/// other name is not registered (404). The body is read raw because the
/// signature covers the exact bytes.
pub type WebhookController {
  WebhookController(
    handle_webhook: fn(HandleWebhookInput) -> Result(Nil, AppError),
    parser: WebhookParser,
  )
}

pub fn handle(
  controller: WebhookController,
  req: Request,
  requested: String,
) -> Response {
  let parser = controller.parser
  use <- bool.lazy_guard(requested != parser.name, fn() {
    response.error(errors.gateway_not_registered(requested))
  })
  use payload <- request.require(case wisp.read_body_bits(req) {
    Ok(<<>>) -> Error(errors.empty_webhook_payload())
    Ok(payload) -> Ok(payload)
    Error(Nil) -> Error(errors.invalid_request_body())
  })
  use signature <- request.require(
    case request.header(req, string.lowercase(parser.signature_header)) {
      "" -> Error(errors.missing_webhook_signature())
      signature -> Ok(signature)
    },
  )
  use event <- request.require(
    parser.parse_event(payload, signature)
    |> result.map_error(error.with_cause(errors.invalid_webhook_signature(), _)),
  )
  use _ <- request.require(
    controller.handle_webhook(HandleWebhookInput(
      gateway_name: parser.name,
      event:,
    )),
  )
  wisp.ok()
}
