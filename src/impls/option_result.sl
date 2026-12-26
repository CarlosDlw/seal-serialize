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
use ser::VariantShape;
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
        <T as Serialize>::serialize(value, serializer)?;
        serializer.serialize_some_end()
      }
      Option::None => serializer.serialize_none(),
    }
  }
}

impl<T: Deserialize> Deserialize for Option<T> {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<Option<T>, Error> {
    if decoder.begin_option()? {
      let value = <T as Deserialize>::deserialize(decoder)?;
      decoder.end_option()?;
      Result::Ok(Option::Some(value))
    } else {
      Result::Ok(Option::None)
    }
  }
}

impl<T: Serialize, E: Serialize> Serialize for Result<T, E> {
  func serialize<S: Serializer>(
    self: *Result<T, E>,
    serializer: *mut S,
  ) -> Result<(), Error> {
    match self {
      Result::Ok(value) => {
        serializer.serialize_variant(
          "Result",
          "Ok",
          VariantShape::Newtype,
          1usize,
        )?;
        <T as Serialize>::serialize(value, serializer)?;
        serializer.serialize_variant_end()
      }
      Result::Err(error) => {
        serializer.serialize_variant(
          "Result",
          "Err",
          VariantShape::Newtype,
          1usize,
        )?;
        <E as Serialize>::serialize(error, serializer)?;
        serializer.serialize_variant_end()
      }
    }
  }
}

impl<T: Deserialize, E: Deserialize> Deserialize for Result<T, E> {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<Result<T, E>, Error> {
    let variant = decoder.begin_variant("Result")?;
    if variant.as_str() == "Ok" {
      decoder.variant_shape(VariantShape::Newtype, 1usize)?;
      let value = <T as Deserialize>::deserialize(decoder)?;
      decoder.end_variant()?;
      return Result::Ok(Result::Ok(value));
    }
    if variant.as_str() == "Err" {
      decoder.variant_shape(VariantShape::Newtype, 1usize)?;
      let error = <E as Deserialize>::deserialize(decoder)?;
      decoder.end_variant()?;
      return Result::Ok(Result::Err(error));
    }
    Result::Err(decoder.unknown_variant("Result", variant.as_str()))
  }
}
