import gleam/bit_array
import gleam/crypto
import gleam/int
import gleam/string
import modules/users/domain/password_hasher.{type PasswordHasher, PasswordHasher}

pub const default_iterations = 600_000

const algorithm = "pbkdf2_sha256"

const salt_bytes = 16

const key_bytes = 32

type Digest {
  Sha256
}

@external(erlang, "crypto", "pbkdf2_hmac")
fn pbkdf2_hmac(
  digest: Digest,
  password: BitArray,
  salt: BitArray,
  iterations: Int,
  key_length: Int,
) -> BitArray

pub fn new(iterations: Int) -> PasswordHasher {
  PasswordHasher(hash: hash(_, iterations), matches: matches)
}

fn hash(plain: String, iterations: Int) -> Result(String, String) {
  let salt = crypto.strong_random_bytes(salt_bytes)
  let key = derive_key(plain, salt, iterations, key_bytes)
  Ok(string.join(
    [
      algorithm,
      int.to_string(iterations),
      bit_array.base64_encode(salt, True),
      bit_array.base64_encode(key, True),
    ],
    "$",
  ))
}

fn matches(hash: String, plain: String) -> Bool {
  case string.split(hash, "$") {
    [name, iterations, salt, key] if name == algorithm ->
      case
        int.parse(iterations),
        bit_array.base64_decode(salt),
        bit_array.base64_decode(key)
      {
        Ok(iterations), Ok(salt), Ok(expected) if iterations > 0 -> {
          let actual =
            derive_key(plain, salt, iterations, bit_array.byte_size(expected))
          crypto.secure_compare(actual, expected)
        }
        _, _, _ -> False
      }
    _ -> False
  }
}

fn derive_key(
  plain: String,
  salt: BitArray,
  iterations: Int,
  length: Int,
) -> BitArray {
  pbkdf2_hmac(Sha256, <<plain:utf8>>, salt, iterations, length)
}
