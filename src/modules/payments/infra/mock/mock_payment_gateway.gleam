//// A programmable in-memory gateway for tests and for running the app without
//// gateway credentials (never in production: the configuration refuses it).
//// It records the latest calls; tests preload the results (or failures) they
//// need. Webhooks are rejected until `set_next_event`, so it never accepts
//// unsigned events by accident.
////
//// The state lives in an actor because the gateway functions are called from
//// the request processes.

import gleam/bit_array
import gleam/dict.{type Dict}
import gleam/erlang/process.{type Subject}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/otp/actor
import modules/plans/contract/payment_gateway.{
  type CreateCheckoutInput, type CreateCustomerInput, type CreatePortalInput,
  type GatewayEvent, type PaymentGateway, type PortalResult, type RefundInput,
  type RefundResult, type StatusSnapshot, type UpdatePaymentMethodInput,
  type WebhookParser, CheckoutResult, PaymentGateway, PortalResult, RefundResult,
  StatusSnapshot, WebhookParser,
}

pub const name = "mock"

pub const signature_header = "Mock-Signature"

/// How many calls it remembers: a long-running app does not grow forever.
pub const max_recorded_calls = 100

/// A call the gateway received, with its input.
pub type Call {
  CreateCustomer(CreateCustomerInput)
  CreateCheckoutSession(CreateCheckoutInput)
  CancelSubscription(String)
  GetSubscriptionStatus(String)
  UpdatePaymentMethod(UpdatePaymentMethodInput)
  RefundPayment(RefundInput)
  GetChargeCustomer(String)
  CreateBillingPortalSession(CreatePortalInput)
  ParseEvent(payload: String, signature: String)
}

pub opaque type Mock {
  Mock(name: String, subject: Subject(Message))
}

type State {
  State(
    calls: List(Call),
    next_checkout_session_id: Option(String),
    next_event: Option(GatewayEvent),
    subscription_status: StatusSnapshot,
    refund_result: RefundResult,
    charge_customer: Option(String),
    portal_result: PortalResult,
    failures: Dict(String, String),
  )
}

type Message {
  Record(call: Call, reply: Subject(Result(State, String)))
  Update(change: fn(State) -> State, reply: Subject(Nil))
  Get(reply: Subject(State))
}

/// Starts a mock gateway. `gateway_name` is what it reports as its name (tests
/// may impersonate another gateway).
pub fn start(gateway_name: String) -> Mock {
  let initial =
    State(
      calls: [],
      next_checkout_session_id: None,
      next_event: None,
      subscription_status: StatusSnapshot(
        status: None,
        current_period_start: None,
        current_period_end: None,
        cancel_at_period_end: False,
      ),
      refund_result: RefundResult(refund_id: "re_mock_123", status: "succeeded"),
      charge_customer: None,
      portal_result: PortalResult(
        url: "https://billing.example.com/mock/portal",
      ),
      failures: dict.new(),
    )
  let assert Ok(started) =
    actor.new(initial) |> actor.on_message(handle) |> actor.start
  Mock(name: gateway_name, subject: started.data)
}

pub fn billing(mock: Mock) -> PaymentGateway {
  PaymentGateway(
    name: mock.name,
    create_customer: fn(input) {
      use _ <- record(mock, CreateCustomer(input))
      "cus_mock_" <> input.email
    },
    create_checkout_session: fn(input) {
      use state <- record(mock, CreateCheckoutSession(input))
      let session_id =
        option.unwrap(state.next_checkout_session_id, "cs_mock_session_123")
      CheckoutResult(
        session_id:,
        session_url: "https://checkout.example.com/mock/" <> session_id,
      )
    },
    cancel_subscription: fn(id) {
      use _ <- record(mock, CancelSubscription(id))
      Nil
    },
    get_subscription_status: fn(id) {
      use state <- record(mock, GetSubscriptionStatus(id))
      state.subscription_status
    },
    update_payment_method: fn(input) {
      use _ <- record(mock, UpdatePaymentMethod(input))
      Nil
    },
    refund_payment: fn(input) {
      use state <- record(mock, RefundPayment(input))
      state.refund_result
    },
    get_charge_customer: fn(charge_id) {
      use state <- record(mock, GetChargeCustomer(charge_id))
      state.charge_customer
    },
    create_billing_portal_session: fn(input) {
      use state <- record(mock, CreateBillingPortalSession(input))
      state.portal_result
    },
  )
}

pub fn webhooks(mock: Mock) -> WebhookParser {
  WebhookParser(
    name: mock.name,
    signature_header:,
    parse_event: fn(payload, signature) {
      let text = bit_array.to_string(payload) |> option.from_result
      let call =
        ParseEvent(payload: option.unwrap(text, ""), signature: signature)
      case record(mock, call, fn(state) { state.next_event }) {
        Ok(Some(event)) -> Ok(event)
        Ok(None) -> Error("mock: parse_event not stubbed")
        Error(reason) -> Error(reason)
      }
    },
  )
}

// Programming the mock

/// Session id of the next checkout (then back to the default).
pub fn set_next_checkout_session_id(mock: Mock, session_id: String) -> Nil {
  update(mock, fn(state) {
    State(..state, next_checkout_session_id: Some(session_id))
  })
}

/// What `parse_event` returns from now on.
pub fn set_next_event(mock: Mock, event: GatewayEvent) -> Nil {
  update(mock, fn(state) { State(..state, next_event: Some(event)) })
}

/// The customer every charge belongs to from now on (none by default).
pub fn set_charge_customer(mock: Mock, customer_id: String) -> Nil {
  update(mock, fn(state) { State(..state, charge_customer: Some(customer_id)) })
}

pub fn set_subscription_status(mock: Mock, status: StatusSnapshot) -> Nil {
  update(mock, fn(state) { State(..state, subscription_status: status) })
}

/// Makes an operation fail with `reason`. `operation` is the field name in
/// `PaymentGateway` ("create_billing_portal_session") or "parse_event".
pub fn fail(mock: Mock, operation: String, reason: String) -> Nil {
  update(mock, fn(state) {
    State(..state, failures: dict.insert(state.failures, operation, reason))
  })
}

/// The latest calls received (up to `max_recorded_calls`), oldest first.
pub fn calls(mock: Mock) -> List(Call) {
  actor.call(mock.subject, 1000, Get).calls |> list.reverse
}

fn update(mock: Mock, change: fn(State) -> State) -> Nil {
  actor.call(mock.subject, 1000, Update(change, _))
}

fn record(mock: Mock, call: Call, result: fn(State) -> a) -> Result(a, String) {
  case actor.call(mock.subject, 1000, Record(call, _)) {
    Ok(state) -> Ok(result(state))
    Error(reason) -> Error(reason)
  }
}

fn handle(state: State, message: Message) -> actor.Next(State, Message) {
  case message {
    Record(call:, reply:) -> {
      let recorded =
        State(
          ..state,
          calls: list.take([call, ..state.calls], max_recorded_calls),
        )
      case dict.get(state.failures, operation(call)) {
        Ok(reason) -> {
          process.send(reply, Error(reason))
          actor.continue(recorded)
        }
        Error(Nil) -> {
          process.send(reply, Ok(state))
          actor.continue(case call {
            CreateCheckoutSession(_) ->
              State(..recorded, next_checkout_session_id: None)
            _ -> recorded
          })
        }
      }
    }
    Update(change:, reply:) -> {
      process.send(reply, Nil)
      actor.continue(change(state))
    }
    Get(reply:) -> {
      process.send(reply, state)
      actor.continue(state)
    }
  }
}

fn operation(call: Call) -> String {
  case call {
    CreateCustomer(_) -> "create_customer"
    CreateCheckoutSession(_) -> "create_checkout_session"
    CancelSubscription(_) -> "cancel_subscription"
    GetSubscriptionStatus(_) -> "get_subscription_status"
    UpdatePaymentMethod(_) -> "update_payment_method"
    RefundPayment(_) -> "refund_payment"
    GetChargeCustomer(_) -> "get_charge_customer"
    CreateBillingPortalSession(_) -> "create_billing_portal_session"
    ParseEvent(..) -> "parse_event"
  }
}
