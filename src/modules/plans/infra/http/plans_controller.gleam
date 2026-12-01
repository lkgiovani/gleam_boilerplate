import gleam/bool
import modules/plans/application/dto.{
  type CreateBillingPortalInput, type CreateBillingPortalOutput,
  type CreatePlanInput, type DeletePlanInput, type GetPlanInput, type PlanOutput,
  type RefundPaymentInput, type RefundPaymentOutput, type SubscribeInput,
  type SubscribeOutput, type SubscriptionOutput, type SubscriptionStatusOutput,
  type UpdatePaymentMethodInput, type UpdatePlanInput,
  type UserSubscriptionInput, CreateBillingPortalInput, CreatePlanInput,
  DeletePlanInput, GetPlanInput, RefundPaymentInput, SubscribeInput,
  UpdatePaymentMethodInput, UpdatePlanInput, UserSubscriptionInput,
}
import modules/plans/domain/errors
import modules/plans/domain/plan.{PlanChanges}
import modules/plans/infra/http/plan_presenter as presenter
import modules/plans/infra/http/plan_schemas as schemas
import shared/domain/error.{type AppError}
import shared/infra/http/auth.{type Principal}
import shared/infra/http/request
import shared/infra/http/response
import wisp.{type Request, type Response}

/// The plan and subscription use cases, already instrumented.
pub type PlansController {
  PlansController(
    create_plan: fn(CreatePlanInput) -> Result(PlanOutput, AppError),
    update_plan: fn(UpdatePlanInput) -> Result(PlanOutput, AppError),
    list_plans: fn(Nil) -> Result(List(PlanOutput), AppError),
    get_plan: fn(GetPlanInput) -> Result(PlanOutput, AppError),
    delete_plan: fn(DeletePlanInput) -> Result(Nil, AppError),
    subscribe: fn(SubscribeInput) -> Result(SubscribeOutput, AppError),
    get_subscription: fn(UserSubscriptionInput) ->
      Result(SubscriptionOutput, AppError),
    cancel_subscription: fn(UserSubscriptionInput) -> Result(Nil, AppError),
    update_payment_method: fn(UpdatePaymentMethodInput) -> Result(Nil, AppError),
    refund_payment: fn(RefundPaymentInput) ->
      Result(RefundPaymentOutput, AppError),
    create_billing_portal: fn(CreateBillingPortalInput) ->
      Result(CreateBillingPortalOutput, AppError),
    get_subscription_status: fn(UserSubscriptionInput) ->
      Result(SubscriptionStatusOutput, AppError),
  )
}

/// POST /api/plans (admin)
pub fn create_plan(controller: PlansController, req: Request) -> Response {
  use body <- request.require_json(req, schemas.create_plan_body())
  controller.create_plan(CreatePlanInput(
    name: body.name,
    slug: body.slug,
    description: body.description,
    price_cents: body.price_cents,
    currency: body.currency,
    billing_interval: body.billing_interval,
    features: body.features,
    sort_order: body.sort_order,
    gateway_price_id: body.gateway_price_id,
  ))
  |> response.respond(201, presenter.plan)
}

/// PUT /api/plans/:id (admin)
pub fn update_plan(
  controller: PlansController,
  req: Request,
  raw_id: String,
) -> Response {
  use plan_id <- request.require(request.positive_int_param("id", raw_id))
  use body <- request.require_json(req, schemas.update_plan_body())
  controller.update_plan(UpdatePlanInput(
    plan_id:,
    changes: PlanChanges(
      name: body.name,
      description: body.description,
      price_cents: body.price_cents,
      currency: body.currency,
      billing_interval: body.billing_interval,
      features: body.features,
      active: body.active,
      sort_order: body.sort_order,
      gateway_price_id: body.gateway_price_id,
    ),
  ))
  |> response.respond(200, presenter.plan)
}

/// GET /api/plans
pub fn list_plans(controller: PlansController) -> Response {
  controller.list_plans(Nil) |> response.respond(200, presenter.plans)
}

/// GET /api/plans/:slug
pub fn get_plan(controller: PlansController, slug: String) -> Response {
  controller.get_plan(GetPlanInput(slug:))
  |> response.respond(200, presenter.plan)
}

/// DELETE /api/plans/:id (admin)
pub fn delete_plan(controller: PlansController, raw_id: String) -> Response {
  use plan_id <- request.require(request.positive_int_param("id", raw_id))
  use _ <- request.require(controller.delete_plan(DeletePlanInput(plan_id:)))
  wisp.no_content()
}

/// POST /api/subscriptions/checkout
pub fn subscribe(
  controller: PlansController,
  req: Request,
  principal: Principal,
) -> Response {
  use body <- request.require_json(req, schemas.subscribe_body())
  controller.subscribe(SubscribeInput(
    user_id: principal.user_id,
    plan_slug: body.plan_slug,
    success_url: body.success_url,
    cancel_url: body.cancel_url,
  ))
  |> response.respond(200, presenter.checkout)
}

/// GET /api/subscriptions/me
pub fn get_subscription(
  controller: PlansController,
  principal: Principal,
) -> Response {
  controller.get_subscription(UserSubscriptionInput(user_id: principal.user_id))
  |> response.respond(200, presenter.subscription)
}

/// POST /api/subscriptions/cancel
pub fn cancel_subscription(
  controller: PlansController,
  principal: Principal,
) -> Response {
  controller.cancel_subscription(UserSubscriptionInput(
    user_id: principal.user_id,
  ))
  |> response.respond(200, fn(_) { presenter.message("subscription canceled") })
}

/// POST /api/subscriptions/me/payment-method
pub fn update_payment_method(
  controller: PlansController,
  req: Request,
  principal: Principal,
) -> Response {
  use payment_method_id <- request.require_json(
    req,
    schemas.payment_method_id_body(),
  )
  use <- require_present(payment_method_id)
  controller.update_payment_method(UpdatePaymentMethodInput(
    user_id: principal.user_id,
    payment_method_id:,
  ))
  |> response.respond(200, fn(_) { presenter.message("payment method updated") })
}

/// POST /api/subscriptions/:id/refund (admin)
pub fn refund_payment(
  controller: PlansController,
  req: Request,
  raw_id: String,
) -> Response {
  use subscription_id <- request.require(request.positive_int_param(
    "id",
    raw_id,
  ))
  use body <- request.require_json(req, schemas.refund_payment_body())
  use <- require_present(body.charge_id)
  controller.refund_payment(RefundPaymentInput(
    subscription_id:,
    charge_id: body.charge_id,
    amount_cents: body.amount_cents,
    reason: body.reason,
  ))
  |> response.respond(200, presenter.refund)
}

/// POST /api/subscriptions/me/portal
pub fn create_billing_portal(
  controller: PlansController,
  req: Request,
  principal: Principal,
) -> Response {
  use return_url <- request.require_json(req, schemas.return_url_body())
  use <- require_present(return_url)
  controller.create_billing_portal(CreateBillingPortalInput(
    user_id: principal.user_id,
    return_url:,
  ))
  |> response.respond(200, presenter.portal)
}

/// GET /api/subscriptions/me/status
pub fn get_subscription_status(
  controller: PlansController,
  principal: Principal,
) -> Response {
  controller.get_subscription_status(UserSubscriptionInput(
    user_id: principal.user_id,
  ))
  |> response.respond(200, presenter.subscription_status)
}

fn require_present(value: String, next: fn() -> Response) -> Response {
  use <- bool.lazy_guard(value == "", fn() {
    response.error(errors.invalid_request_body())
  })
  next()
}
