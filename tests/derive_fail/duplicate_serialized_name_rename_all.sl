// expected-code: macro
// expected-error: duplicate serialized name `foo_bar`: rename one of the conflicting members
use serialization::Serialize;

@derive(Serialize)
@rename_all("snake_case")
struct Config {
  fooBar: i32,
  foo_bar: i32,
}
