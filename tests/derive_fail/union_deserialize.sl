// expected-code: macro
// expected-error: a union writes its own Deserialize: reading an inactive field is undefined
use serialization::Deserialize;

@derive(Deserialize)
union Bits {
  whole: u32,
  half: u16,
}
