import gleam/http.{Delete, Get, Post, Put}
import gleam/json.{type Json}
import gleam/list
import shared/infra/http/openapi.{type Route}

pub fn routes() -> List(Route) {
  let authenticated = [401]
  let administrative = [401, 403]
  let plan_body = [
    #("description", openapi.string()),
    #("price_cents", openapi.integer()),
    #("currency", openapi.string()),
    #("features", openapi.map(openapi.any())),
    #("sort_order", openapi.integer()),
    #("gateway_price_id", openapi.string()),
  ]
  let id = fn(route) {
    openapi.path_param(route, "id", openapi.positive_integer())
  }

  [
    // Plan catalog: public reads, administrative writes.
    openapi.route(Get, "/api/plans", "List the active plans", "Plans")
      |> openapi.response(200, openapi.array(plan())),
    openapi.route(Get, "/api/plans/{slug}", "Find a plan by slug", "Plans")
      |> openapi.response(200, plan())
      |> openapi.errors([404]),
    openapi.route(Post, "/api/plans", "Create a plan (admin)", "Plans")
      |> openapi.secured
      |> openapi.body(
        openapi.object([], [
          #("name", openapi.string()),
          #("slug", openapi.string()),
          #(
            "billing_interval",
            openapi.one_of(["monthly", "yearly", "lifetime"]),
          ),
          ..plan_body
        ]),
      )
      |> openapi.response(201, plan())
      |> openapi.errors([400, 409, 422, ..administrative]),
    openapi.route(Put, "/api/plans/{id}", "Update a plan (admin)", "Plans")
      |> openapi.secured
      |> id
      |> openapi.body(
        openapi.object([], [
          #("name", openapi.string()),
          #(
            "billing_interval",
            openapi.one_of(["monthly", "yearly", "lifetime"]),
          ),
          #("active", openapi.boolean()),
          ..plan_body
        ]),
      )
      |> openapi.response(200, plan())
      |> openapi.errors([400, 404, 422, ..administrative]),
    openapi.route(
      Delete,
      "/api/plans/{id}",
      "Deactivate a plan (admin, soft delete)",
      "Plans",
    )
      |> openapi.secured
      |> id
      |> openapi.empty_response(204)
      |> openapi.errors([404, ..administrative]),
    // Subscriptions of the authenticated user.
    openapi.route(
      Post,
      "/api/subscriptions/checkout",
      "Start a checkout at the payment gateway",
      "Subscriptions",
    )
      |> openapi.secured
      |> openapi.body(strings(["plan_slug", "success_url", "cancel_url"]))
      |> openapi.response(
        200,
        openapi.object(
          [
            #("session_id", openapi.string()),
            #("session_url", openapi.string()),
          ],
          [],
        ),
      )
      |> openapi.errors([400, 404, 500, ..authenticated]),
    openapi.route(
      Get,
      "/api/subscriptions/me",
      "Active subscription of the authenticated user, with its plan",
      "Subscriptions",
    )
      |> openapi.secured
      |> openapi.response(200, subscription())
      |> openapi.errors([404, ..authenticated]),
    openapi.route(
      Post,
      "/api/subscriptions/cancel",
      "Cancel the active subscription",
      "Subscriptions",
    )
      |> openapi.secured
      |> openapi.response(200, openapi.message())
      |> openapi.errors([404, ..authenticated]),
    openapi.route(
      Post,
      "/api/subscriptions/me/payment-method",
      "Replace the default payment method",
      "Subscriptions",
    )
      |> openapi.secured
      |> openapi.body(strings(["payment_method_id"]))
      |> openapi.response(200, openapi.message())
      |> openapi.errors([400, 404, ..authenticated]),
    openapi.route(
      Get,
      "/api/subscriptions/me/status",
      "Live subscription state at the gateway",
      "Subscriptions",
    )
      |> openapi.secured
      |> openapi.response(
        200,
        openapi.object(
          [
            #("status", openapi.string()),
            #("cancel_at_period_end", openapi.boolean()),
          ],
          [
            #("current_period_start", openapi.date_time()),
            #("current_period_end", openapi.date_time()),
          ],
        ),
      )
      |> openapi.errors([404, ..authenticated]),
    openapi.route(
      Post,
      "/api/subscriptions/me/portal",
      "Open a session of the gateway billing portal",
      "Subscriptions",
    )
      |> openapi.secured
      |> openapi.body(strings(["return_url"]))
      |> openapi.response(200, openapi.object([#("url", openapi.string())], []))
      |> openapi.errors([400, 404, ..authenticated]),
    openapi.route(
      Post,
      "/api/subscriptions/{id}/refund",
      "Refund a charge of a subscription (admin)",
      "Subscriptions",
    )
      |> openapi.secured
      |> id
      |> openapi.body(
        openapi.object([], [
          #("charge_id", openapi.string()),
          #("amount_cents", openapi.positive_integer()),
          #("reason", openapi.string()),
        ]),
      )
      |> openapi.response(
        200,
        openapi.object(
          [#("refund_id", openapi.string()), #("status", openapi.string())],
          [],
        ),
      )
      |> openapi.errors([400, 404, 422, ..administrative]),
    // Gateway webhook: authenticated by the signature over the raw body.
    openapi.route(
      Post,
      "/api/webhooks/{gateway}",
      "Payment gateway webhook",
      "Webhooks",
    )
      |> openapi.describe(
        "Verified with the gateway signature header (e.g. Stripe-Signature).",
      )
      |> openapi.empty_response(200)
      |> openapi.errors([400, 404]),
  ]
}

/// Missing fields read as "", so the use case answers with its own 400.
fn strings(names: List(String)) -> Json {
  openapi.object([], list.map(names, fn(name) { #(name, openapi.string()) }))
}

fn plan() -> Json {
  openapi.object(
    [
      #("id", openapi.integer()),
      #("name", openapi.string()),
      #("slug", openapi.string()),
      #("price_cents", openapi.integer()),
      #("currency", openapi.string()),
      #("billing_interval", openapi.string()),
      #("features", openapi.map(openapi.any())),
      #("active", openapi.boolean()),
      #("sort_order", openapi.integer()),
      #("gateway_name", openapi.string()),
      #("created_at", openapi.date_time()),
    ],
    [
      #("description", openapi.string()),
      #("gateway_price_id", openapi.string()),
      #("updated_at", openapi.date_time()),
    ],
  )
}

fn subscription() -> Json {
  openapi.object(
    [
      #("id", openapi.integer()),
      #("user_id", openapi.integer()),
      #("plan_id", openapi.integer()),
      #("status", openapi.string()),
      #("gateway_name", openapi.string()),
      #("cancel_at_period_end", openapi.boolean()),
      #("created_at", openapi.date_time()),
    ],
    [
      #("gateway_subscription_id", openapi.string()),
      #("gateway_customer_id", openapi.string()),
      #("current_period_start", openapi.date_time()),
      #("current_period_end", openapi.date_time()),
      #("canceled_at", openapi.date_time()),
      #("trial_end", openapi.date_time()),
      #("updated_at", openapi.date_time()),
      #("plan", plan()),
    ],
  )
}
