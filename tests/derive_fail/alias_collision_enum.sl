// expected-code: macro
// expected-error: duplicate serialized name `legacy`: rename one of the conflicting members
use serialization::Deserialize;

@derive(Deserialize)
enum Mode {
  @alias("legacy")
  Automatic,
  @rename("legacy")
  Manual,
}
