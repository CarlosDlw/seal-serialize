// expected-code: macro
// expected-error: `@rename` expects one non-empty string literal
use serialization::Serialize;

@derive(Serialize)
struct Config {
  @rename()
  value: i32,
}
