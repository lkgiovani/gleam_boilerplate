import gleam/dict
import gleam/dynamic/decode.{type Decoder}
import gleam/json.{type Json}

pub fn parse(raw: String) -> Result(Json, json.DecodeError) {
  json.parse(raw, value())
}

fn value() -> Decoder(Json) {
  use <- decode.recursive
  decode.one_of(decode.string |> decode.map(json.string), [
    decode.bool |> decode.map(json.bool),
    decode.int |> decode.map(json.int),
    decode.float |> decode.map(json.float),
    decode.list(value()) |> decode.map(json.preprocessed_array),
    decode.dict(decode.string, value())
      |> decode.map(fn(fields) { json.object(dict.to_list(fields)) }),
    decode.success(json.null()),
  ])
}
