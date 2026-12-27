// expected-code: macro
// expected-error: `@rename` requires a non-empty name
use serialization::Serialize;

@derive(Serialize)
struct Config {
  @rename("")
  value: i32,
}
