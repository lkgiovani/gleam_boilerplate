import gleam/dict.{type Dict}
import gleam/erlang/process.{type Subject}
import gleam/otp/actor

pub opaque type Table(a) {
  Table(Subject(Message(a)))
}

type Message(a) {
  Put(key: String, value: a, reply: Subject(Nil))
  Get(key: String, reply: Subject(Result(a, Nil)))
  Delete(key: String, reply: Subject(Nil))
  All(reply: Subject(List(a)))
  NextId(reply: Subject(Int))
  Snapshot(reply: Subject(State(a)))
  Restore(state: State(a), reply: Subject(Nil))
}

type State(a) {
  State(rows: Dict(String, a), last_id: Int)
}

pub fn new() -> Table(a) {
  let assert Ok(started) =
    actor.new(State(rows: dict.new(), last_id: 0))
    |> actor.on_message(handle)
    |> actor.start
  Table(started.data)
}

pub fn put(table: Table(a), key: String, value: a) -> Nil {
  let Table(subject) = table
  actor.call(subject, 1000, Put(key, value, _))
}

pub fn get(table: Table(a), key: String) -> Result(a, Nil) {
  let Table(subject) = table
  actor.call(subject, 1000, Get(key, _))
}

pub fn delete(table: Table(a), key: String) -> Nil {
  let Table(subject) = table
  actor.call(subject, 1000, Delete(key, _))
}

pub fn values(table: Table(a)) -> List(a) {
  let Table(subject) = table
  actor.call(subject, 1000, All)
}

pub fn next_id(table: Table(a)) -> Int {
  let Table(subject) = table
  actor.call(subject, 1000, NextId)
}

pub fn checkpoint(table: Table(a)) -> fn() -> Nil {
  let Table(subject) = table
  let saved = actor.call(subject, 1000, Snapshot)
  fn() { actor.call(subject, 1000, Restore(saved, _)) }
}

fn handle(
  state: State(a),
  message: Message(a),
) -> actor.Next(State(a), Message(a)) {
  case message {
    Put(key:, value:, reply:) -> {
      process.send(reply, Nil)
      actor.continue(State(..state, rows: dict.insert(state.rows, key, value)))
    }
    Get(key:, reply:) -> {
      process.send(reply, dict.get(state.rows, key))
      actor.continue(state)
    }
    Delete(key:, reply:) -> {
      process.send(reply, Nil)
      actor.continue(State(..state, rows: dict.delete(state.rows, key)))
    }
    All(reply:) -> {
      process.send(reply, dict.values(state.rows))
      actor.continue(state)
    }
    Snapshot(reply:) -> {
      process.send(reply, state)
      actor.continue(state)
    }
    Restore(state: saved, reply:) -> {
      process.send(reply, Nil)
      actor.continue(saved)
    }
    NextId(reply:) -> {
      process.send(reply, state.last_id + 1)
      actor.continue(State(..state, last_id: state.last_id + 1))
    }
  }
}
