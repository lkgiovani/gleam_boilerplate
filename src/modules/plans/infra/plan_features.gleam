//// JSON <-> the domain's `FeatureValue`, shared by the HTTP schemas and the
//// `features` JSONB column.

import gleam/dict
import gleam/dynamic/decode.{type Decoder}
import gleam/json.{type Json}
import gleam/list
import modules/plans/domain/plan.{
  type FeatureValue, type Features, FeatureBool, FeatureFloat, FeatureInt,
  FeatureList, FeatureNull, FeatureObject, FeatureString,
}

/// Any JSON value.
pub fn decoder() -> Decoder(FeatureValue) {
  use <- decode.recursive
  decode.one_of(decode.string |> decode.map(FeatureString), [
    decode.bool |> decode.map(FeatureBool),
    decode.int |> decode.map(FeatureInt),
    decode.float |> decode.map(FeatureFloat),
    decode.list(decoder()) |> decode.map(FeatureList),
    decode.dict(decode.string, decoder())
      |> decode.map(fn(fields) { FeatureObject(dict.to_list(fields)) }),
    decode.success(FeatureNull),
  ])
}

pub fn to_json(value: FeatureValue) -> Json {
  case value {
    FeatureBool(flag) -> json.bool(flag)
    FeatureInt(number) -> json.int(number)
    FeatureFloat(number) -> json.float(number)
    FeatureString(text) -> json.string(text)
    FeatureNull -> json.null()
    FeatureList(items) -> json.preprocessed_array(list.map(items, to_json))
    FeatureObject(fields) -> features_to_json(fields)
  }
}

pub fn features_to_json(features: Features) -> Json {
  json.object(list.map(features, fn(field) { #(field.0, to_json(field.1)) }))
}

/// The features stored as JSON text; anything that is not an object reads as
/// no features.
pub fn parse_features(raw: String) -> Features {
  case json.parse(raw, decoder()) {
    Ok(FeatureObject(fields)) -> fields
    _ -> []
  }
}
