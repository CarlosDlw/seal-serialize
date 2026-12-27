// expected-code: macro
// expected-error: duplicate serialized name `same`: rename one of the conflicting members
use serialization::Serialize;

@derive(Serialize)
enum Mode {
  @rename("same")
  Automatic,
  @rename("same")
  Manual,
}
