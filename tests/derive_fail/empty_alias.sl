// expected-code: macro
// expected-error: `@alias` requires a non-empty name
use serialization::Deserialize;

@derive(Deserialize)
struct Config {
  @alias("")
  value: i32,
}
