import gleam/json.{type Json}
import gleam/option.{type Option, Some}
import gleam/time/calendar
import gleam/time/timestamp.{type Timestamp}
import modules/auth/application/dto.{type TokensOutput}
import modules/users/contract/accounts.{type Account}
import shared/infra/http/raw_json

pub fn user(account: Account) -> Json {
  [
    Some(#("id", json.int(account.id))),
    Some(#("name", json.string(account.name))),
    Some(#("email", json.string(account.email))),
    Some(#("img_url", json.nullable(account.img_url, json.string))),
    Some(#("admin", json.bool(account.admin))),
    Some(#("active", json.bool(account.active))),
    Some(#("email_verified", json.bool(account.email_verified))),
    Some(#("source", json.string(account.source))),
    optional(
      "metadata",
      option.then(account.metadata, fn(raw) {
        raw_json.parse(raw) |> option.from_result
      }),
    ),
    optional("last_access", option.map(account.last_access, iso8601)),
    Some(#("created_at", iso8601(account.created_at))),
    optional("updated_at", option.map(account.updated_at, iso8601)),
  ]
  |> option.values
  |> json.object
}

pub fn token_pair(tokens: TokensOutput) -> Json {
  json.object([
    #("access_token", json.string(tokens.access_token)),
    #("refresh_token", json.string(tokens.refresh_token)),
    #("expires_in", json.int(tokens.expires_in)),
  ])
}

pub fn message(text: String) -> Json {
  json.object([#("message", json.string(text))])
}

fn optional(key: String, value: Option(Json)) -> Option(#(String, Json)) {
  option.map(value, fn(value) { #(key, value) })
}

fn iso8601(at: Timestamp) -> Json {
  json.string(timestamp.to_rfc3339(at, calendar.utc_offset))
}
