// expected-code: macro
// expected-error: duplicate serialized name `second`: rename one of the conflicting members
use serialization::Deserialize;

@derive(Deserialize)
struct Config {
  @alias("second")
  first: i32,
  second: i32,
}
