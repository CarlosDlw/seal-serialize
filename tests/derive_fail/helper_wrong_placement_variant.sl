// expected-code: macro
// expected-error: `@skip` applies to a field, not to an enum variant
use serialization::Serialize;

@derive(Serialize)
enum Mode {
  @skip
  Automatic,
  Manual,
}
