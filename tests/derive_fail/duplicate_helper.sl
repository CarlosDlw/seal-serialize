// expected-code: macro
// expected-error: `@skip` appears more than once on this field
use serialization::Serialize;

@derive(Serialize)
struct Config {
  @skip
  @skip
  value: i32,
}
