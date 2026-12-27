// expected-code: macro
// expected-error: duplicate serialized name `value`: rename one of the conflicting members
use serialization::Deserialize;

@derive(Deserialize)
struct Config {
  @rename("value")
  first: i32,
  @rename("value")
  second: i32,
}
