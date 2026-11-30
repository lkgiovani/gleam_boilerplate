import gleam/json.{type Json}
import gleam/option.{type Option, Some}
import gleam/time/calendar
import gleam/time/timestamp.{type Timestamp}
import modules/users/application/dto.{type ProfileOutput, type UserOutput}
import shared/infra/http/raw_json

pub fn user_summary(user: UserOutput) -> Json {
  json.object([
    #("id", json.int(user.id)),
    #("name", json.string(user.name)),
    #("email", json.string(user.email)),
  ])
}

pub fn profile(profile: ProfileOutput) -> Json {
  [
    Some(#("id", json.int(profile.id))),
    Some(#("name", json.string(profile.name))),
    Some(#("email", json.string(profile.email))),
    Some(#("img_url", json.nullable(profile.img_url, json.string))),
    Some(#("admin", json.bool(profile.admin))),
    Some(#("active", json.bool(profile.active))),
    Some(#("email_verified", json.bool(profile.email_verified))),
    Some(#("source", json.string(profile.source))),
    optional("metadata", option.then(profile.metadata, parse_json)),
    optional("last_access", option.map(profile.last_access, iso8601)),
    Some(#("created_at", iso8601(profile.created_at))),
    optional("updated_at", option.map(profile.updated_at, iso8601)),
  ]
  |> option.values
  |> json.object
}

fn optional(key: String, value: Option(Json)) -> Option(#(String, Json)) {
  option.map(value, fn(value) { #(key, value) })
}

fn parse_json(raw: String) -> Option(Json) {
  raw_json.parse(raw) |> option.from_result
}

fn iso8601(at: Timestamp) -> Json {
  json.string(timestamp.to_rfc3339(at, calendar.utc_offset))
}
