// expected-code: E3039
// expected-error: is not satisfied by `NoDefault`
use serialization::Deserialize;

struct NoDefault {
  value: i32,
}

@derive(Deserialize)
struct Config {
  @default_value
  inner: NoDefault,
}
