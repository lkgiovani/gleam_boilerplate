import modules/plans/application/usecases/cancel_subscription
import modules/plans/application/usecases/check_feature_access
import modules/plans/application/usecases/create_billing_portal
import modules/plans/application/usecases/create_plan
import modules/plans/application/usecases/delete_plan
import modules/plans/application/usecases/get_plan
import modules/plans/application/usecases/get_subscription
import modules/plans/application/usecases/get_subscription_status
import modules/plans/application/usecases/handle_webhook.{
  type FollowUp, type Stores, Stores,
}
import modules/plans/application/usecases/list_plans
import modules/plans/application/usecases/refund_payment
import modules/plans/application/usecases/subscribe
import modules/plans/application/usecases/update_payment_method
import modules/plans/application/usecases/update_plan
import modules/plans/contract/payment_gateway.{
  type PaymentGateway, type WebhookParser,
}
import modules/plans/domain/billing_customer_repository.{
  type BillingCustomerRepository,
}
import modules/plans/domain/payment_event_repository.{
  type PaymentEventRepository,
}
import modules/plans/domain/plan_repository.{type PlanRepository}
import modules/plans/domain/subscription_repository.{type SubscriptionRepository}
import modules/plans/infra/http/feature_gate.{type FeatureGate, FeatureGate}
import modules/plans/infra/http/plans_controller.{
  type PlansController, PlansController,
}
import modules/plans/infra/http/webhook_controller.{
  type WebhookController, WebhookController,
}
import modules/plans/infra/persistence/pg_billing_customer_repository
import modules/plans/infra/persistence/pg_payment_event_repository
import modules/plans/infra/persistence/pg_plan_repository
import modules/plans/infra/persistence/pg_subscription_repository
import modules/users/contract/accounts.{type Accounts}
import pog
import shared/domain/error.{type AppError}
import shared/infra/http/origin
import shared/infra/observability/instrument.{instrument}
import shared/infra/persistence/postgres
import wisp

pub type PlansModule {
  PlansModule(
    controller: PlansController,
    webhooks: WebhookController,
    /// Plan-based feature gating for the app's own routes.
    feature_gate: FeatureGate,
  )
}

pub type Ports {
  Ports(
    plans: PlanRepository,
    subscriptions: SubscriptionRepository,
    events: PaymentEventRepository,
    customers: BillingCustomerRepository,
    accounts: Accounts,
    gateway: PaymentGateway,
    parser: WebhookParser,
    /// Whether a checkout or the billing portal may send the user back to
    /// this URL.
    is_allowed_return_url: fn(String) -> Bool,
    log_info: fn(String) -> Nil,
    log_warning: fn(String) -> Nil,
  )
}

/// The transaction of the webhook: the work gets the repositories bound to it.
pub type WebhookTransaction =
  fn(fn(Stores) -> Result(List(FollowUp), AppError)) ->
    Result(List(FollowUp), AppError)

/// The gateway ports come from modules/payments. `allowed_return_origins` are
/// the origins (`https://app.example.com`) the gateway may send users back to.
pub fn new(
  db: pog.Connection,
  accounts: Accounts,
  gateway: PaymentGateway,
  parser: WebhookParser,
  allowed_return_origins allowed_return_origins: List(String),
) -> PlansModule {
  build(
    Ports(
      plans: pg_plan_repository.new(db),
      subscriptions: pg_subscription_repository.new(db),
      events: pg_payment_event_repository.new(db),
      customers: pg_billing_customer_repository.new(db),
      accounts:,
      gateway:,
      parser:,
      is_allowed_return_url: origin.allows(allowed_return_origins, _),
      log_info: wisp.log_info,
      log_warning: wisp.log_warning,
    ),
    postgres.transaction(db, fn(conn) {
      Stores(
        subscriptions: pg_subscription_repository.locking(conn),
        events: pg_payment_event_repository.new(conn),
        plans: pg_plan_repository.new(conn),
      )
    }),
  )
}

pub fn build(ports: Ports, webhook_tx: WebhookTransaction) -> PlansModule {
  let plans = ports.plans
  let subscriptions = ports.subscriptions
  let gateway = ports.gateway

  let create = create_plan.Deps(plans:, gateway_name: gateway.name)
  let checkout =
    subscribe.Deps(
      plans:,
      subscriptions:,
      customers: ports.customers,
      accounts: ports.accounts,
      gateway:,
      is_allowed_return_url: ports.is_allowed_return_url,
    )
  let current = get_subscription.Deps(subscriptions:, plans:)
  let cancel =
    cancel_subscription.Deps(
      subscriptions:,
      gateway:,
      log_warning: ports.log_warning,
    )
  let status = get_subscription_status.Deps(subscriptions:, gateway:)
  let payment_method = update_payment_method.Deps(subscriptions:, gateway:)
  let portal =
    create_billing_portal.Deps(
      subscriptions:,
      gateway:,
      is_allowed_return_url: ports.is_allowed_return_url,
    )
  let refund = refund_payment.Deps(subscriptions:, gateway:)
  let feature = check_feature_access.Deps(subscriptions:, plans:)
  let webhook =
    handle_webhook.Deps(
      events: ports.events,
      in_tx: webhook_tx,
      gateway:,
      log_info: ports.log_info,
      log_warning: ports.log_warning,
    )

  PlansModule(
    controller: PlansController(
      create_plan: instrument("plans.create_plan", create_plan.execute(
        create,
        _,
      )),
      update_plan: instrument("plans.update_plan", update_plan.execute(plans, _)),
      list_plans: instrument("plans.list_plans", list_plans.execute(plans, _)),
      get_plan: instrument("plans.get_plan", get_plan.execute(plans, _)),
      delete_plan: instrument("plans.delete_plan", delete_plan.execute(plans, _)),
      subscribe: instrument("plans.subscribe", subscribe.execute(checkout, _)),
      get_subscription: instrument(
        "plans.get_subscription",
        get_subscription.execute(current, _),
      ),
      cancel_subscription: instrument(
        "plans.cancel_subscription",
        cancel_subscription.execute(cancel, _),
      ),
      update_payment_method: instrument(
        "plans.update_payment_method",
        update_payment_method.execute(payment_method, _),
      ),
      refund_payment: instrument("plans.refund_payment", refund_payment.execute(
        refund,
        _,
      )),
      create_billing_portal: instrument(
        "plans.create_billing_portal",
        create_billing_portal.execute(portal, _),
      ),
      get_subscription_status: instrument(
        "plans.get_subscription_status",
        get_subscription_status.execute(status, _),
      ),
    ),
    webhooks: WebhookController(
      handle_webhook: instrument("plans.handle_webhook", handle_webhook.execute(
        webhook,
        _,
      )),
      parser: ports.parser,
    ),
    feature_gate: FeatureGate(
      check_access: instrument(
        "plans.check_feature_access",
        check_feature_access.execute(feature, _),
      ),
    ),
  )
}
