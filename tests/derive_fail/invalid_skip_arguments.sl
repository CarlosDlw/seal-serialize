// expected-code: macro
// expected-error: `@skip` takes no arguments
use serialization::Serialize;

@derive(Serialize)
struct Config {
  @skip(true)
  value: i32,
}
