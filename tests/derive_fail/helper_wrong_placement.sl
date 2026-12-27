// expected-code: E2319
// expected-error: decorates the annotated type, not a member
use serialization::Serialize;

@derive(Serialize)
struct Config {
  @rename_all("snake_case")
  value: i32,
}
