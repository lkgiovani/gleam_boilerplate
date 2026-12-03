import shared/domain/error.{type AppError}

// Validation

pub fn missing_plan_name() -> AppError {
  error.invalid_argument("plan name is required")
}

pub fn missing_plan_slug() -> AppError {
  error.invalid_argument("plan slug is required")
}

pub fn invalid_billing_interval() -> AppError {
  error.invalid_argument(
    "billing_interval must be monthly, yearly, or lifetime",
  )
}

pub fn invalid_plan_features() -> AppError {
  error.invalid_argument("features must be a JSON object")
}

pub fn invalid_plan_currency() -> AppError {
  error.invalid_argument("currency cannot be empty")
}

pub fn invalid_request_body() -> AppError {
  error.invalid_argument("invalid request body")
}

pub fn already_subscribed() -> AppError {
  error.invalid_argument("user already has an active subscription")
}

pub fn return_url_not_allowed() -> AppError {
  error.invalid_argument(
    "return URL must be an https URL of an allowed origin (ALLOWED_RETURN_ORIGINS)",
  )
}

pub fn charge_not_in_subscription() -> AppError {
  error.invalid_argument(
    "charge was not billed to this subscription's customer",
  )
}

pub fn missing_gateway_price() -> AppError {
  error.invalid_argument("plan has no gateway price configured")
}

pub fn empty_webhook_payload() -> AppError {
  error.invalid_argument("empty webhook payload")
}

pub fn missing_webhook_signature() -> AppError {
  error.invalid_argument("missing webhook signature header")
}

pub fn invalid_webhook_signature() -> AppError {
  error.invalid_argument("invalid webhook signature")
}

pub fn invalid_gateway_event() -> AppError {
  error.invalid_argument("invalid gateway event payload")
}

// Access

pub fn active_subscription_required() -> AppError {
  error.permission_denied("active subscription required")
}

pub fn feature_not_in_plan(feature: String) -> AppError {
  error.permission_denied("plan does not include feature: " <> feature)
}

// Not found

pub fn plan_not_found() -> AppError {
  error.not_found("Plan not found")
}

pub fn active_subscription_not_found() -> AppError {
  error.not_found("Active subscription not found")
}

pub fn subscription_not_found() -> AppError {
  error.not_found("Subscription not found")
}

pub fn payment_event_not_found() -> AppError {
  error.not_found("Payment event not found")
}

pub fn billing_customer_not_found() -> AppError {
  error.not_found("Billing customer not found")
}

pub fn customer_not_found_in_gateway() -> AppError {
  error.not_found("customer not found in payment gateway")
}

pub fn gateway_not_registered(name: String) -> AppError {
  error.not_found("payment gateway \"" <> name <> "\" not registered")
}

// Internal (reportable): callers attach the gateway or database failure with
// `error.with_cause`.

pub fn failed_to_load_plan() -> AppError {
  error.internal("failed to load plan")
}

pub fn failed_to_create_customer() -> AppError {
  error.internal("failed to create payment customer")
}

pub fn failed_to_create_checkout() -> AppError {
  error.internal("failed to create checkout session")
}

pub fn failed_to_create_subscription() -> AppError {
  error.internal("failed to create subscription record")
}

pub fn failed_to_update_payment_method() -> AppError {
  error.internal("failed to update payment method")
}

pub fn failed_to_create_portal_session() -> AppError {
  error.internal("failed to create billing portal session")
}

pub fn failed_to_refund_payment() -> AppError {
  error.internal("failed to refund payment")
}

pub fn failed_to_fetch_subscription_status() -> AppError {
  error.internal("failed to fetch subscription status from gateway")
}
