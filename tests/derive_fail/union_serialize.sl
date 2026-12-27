// expected-code: macro
// expected-error: a union writes its own Serialize: reading an inactive field is undefined
use serialization::Serialize;

@derive(Serialize)
union Bits {
  whole: u32,
  half: u16,
}
