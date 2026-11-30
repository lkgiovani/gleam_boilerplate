import gleam/option.{Some}
import gleam/result
import gleam/string
import modules/auth/domain/token_blacklist.{type TokenBlacklist, TokenBlacklist}
import valkyrie

const prefix = "blacklist:"

const timeout_ms = 1000

pub fn new(redis: valkyrie.Connection) -> TokenBlacklist {
  TokenBlacklist(
    revoke: fn(token_id, ttl_seconds) {
      let options =
        valkyrie.SetOptions(
          ..valkyrie.default_set_options(),
          expiry_option: Some(valkyrie.ExpirySeconds(int_max(ttl_seconds, 1))),
        )
      valkyrie.set(redis, prefix <> token_id, "1", Some(options), timeout_ms)
      |> result.replace(Nil)
      |> result.map_error(string.inspect)
    },
    is_revoked: fn(token_id) {
      valkyrie.exists(redis, [prefix <> token_id], timeout_ms)
      |> result.map(fn(count) { count > 0 })
      |> result.map_error(string.inspect)
    },
  )
}

fn int_max(a: Int, b: Int) -> Int {
  case a > b {
    True -> a
    False -> b
  }
}
