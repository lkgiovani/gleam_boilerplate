import gleam/http.{Delete, Get, Post, Put}
import modules/plans/infra/http/plans_controller.{type PlansController}
import modules/plans/infra/http/webhook_controller.{type WebhookController}
import shared/infra/http/auth.{type Authenticator}
import shared/infra/http/response
import wisp.{type Request, type Response}

/// /api/plans: public reads, administrative writes.
pub fn handle_plans(
  req: Request,
  segments: List(String),
  controller: PlansController,
  authenticator: Authenticator,
) -> Response {
  case req.method, segments {
    Get, [] -> plans_controller.list_plans(controller)
    Get, [slug] -> plans_controller.get_plan(controller, slug)
    Post, [] -> {
      use principal <- auth.require_principal(req, authenticator)
      use <- auth.require_admin(principal)
      plans_controller.create_plan(controller, req)
    }
    Put, [id] -> {
      use principal <- auth.require_principal(req, authenticator)
      use <- auth.require_admin(principal)
      plans_controller.update_plan(controller, req, id)
    }
    Delete, [id] -> {
      use principal <- auth.require_principal(req, authenticator)
      use <- auth.require_admin(principal)
      plans_controller.delete_plan(controller, id)
    }
    _, _ -> response.route_not_found(req)
  }
}

/// /api/subscriptions: the subscription of the authenticated user; refunds are
/// administrative.
pub fn handle_subscriptions(
  req: Request,
  segments: List(String),
  controller: PlansController,
  authenticator: Authenticator,
) -> Response {
  case req.method, segments {
    Post, ["checkout"] -> {
      use principal <- auth.require_principal(req, authenticator)
      plans_controller.subscribe(controller, req, principal)
    }
    Get, ["me"] -> {
      use principal <- auth.require_principal(req, authenticator)
      plans_controller.get_subscription(controller, principal)
    }
    Post, ["cancel"] -> {
      use principal <- auth.require_principal(req, authenticator)
      plans_controller.cancel_subscription(controller, principal)
    }
    Post, ["me", "payment-method"] -> {
      use principal <- auth.require_principal(req, authenticator)
      plans_controller.update_payment_method(controller, req, principal)
    }
    Get, ["me", "status"] -> {
      use principal <- auth.require_principal(req, authenticator)
      plans_controller.get_subscription_status(controller, principal)
    }
    Post, ["me", "portal"] -> {
      use principal <- auth.require_principal(req, authenticator)
      plans_controller.create_billing_portal(controller, req, principal)
    }
    Post, [id, "refund"] -> {
      use principal <- auth.require_principal(req, authenticator)
      use <- auth.require_admin(principal)
      plans_controller.refund_payment(controller, req, id)
    }
    _, _ -> response.route_not_found(req)
  }
}

/// /api/webhooks/:gateway: authenticated by the gateway signature over the raw
/// body, not by a token.
pub fn handle_webhooks(
  req: Request,
  segments: List(String),
  controller: WebhookController,
) -> Response {
  case req.method, segments {
    Post, [gateway] -> webhook_controller.handle(controller, req, gateway)
    _, _ -> response.route_not_found(req)
  }
}
