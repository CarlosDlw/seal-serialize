//! Serialize and Deserialize for `Option`.
//!
//! JSON `null` and `Option::None` share the same absent representation. A serializer
//! receives an explicit Some marker before the payload, which JSON ignores and
//! binary formats use for their own tag.

module impls::option_result;

use de::Decoder;
use de::Deserialize;
use error::Error;
use ser::Serialize;
use ser::Serializer;
use std::option::Option;
use std::result::Result;

impl<T: Serialize> Serialize for Option<T> {
  func serialize<S: Serializer>(
    self: *Option<T>,
    serializer: *mut S,
  ) -> Result<(), Error> {
    match self {
      Option::Some(value) => {
        serializer.serialize_some()?;
        <T as Serialize>::serialize(value, serializer)
      }
      Option::None => serializer.serialize_none(),
    }
  }
}

impl<T: Deserialize> Deserialize for Option<T> {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<Option<T>, Error> {
    if decoder.begin_option()? {
      Result::Ok(Option::Some(<T as Deserialize>::deserialize(decoder)?))
    } else {
      Result::Ok(Option::None)
    }
  }
}
