// expected-code: E2319
// expected-error: decorates a member, not the annotated type
use serialization::Deserialize;

@derive(Deserialize)
@alias("config")
struct Config {
  value: i32,
}
