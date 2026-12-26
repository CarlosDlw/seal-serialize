//! Serialize and Deserialize for pointer wrappers.
//!
//! `Box<T>` serializes and deserializes its pointee transparently with fallible
//! allocation. Shared references `*T` are serialize-only and write the pointee
//! without cloning it.

module impls::pointer;

use de::Decoder;
use de::Deserialize;
use error::Error;
use error::ErrorKind;
use ser::Serialize;
use ser::Serializer;
use std::boxed::Box;
use std::result::Result;

impl<T: Serialize + ?Sized> Serialize for Box<T> {
  func serialize<S: Serializer>(
    self: *Box<T>,
    serializer: *mut S,
  ) -> Result<(), Error> {
    <T as Serialize>::serialize((*self).as_ref(), serializer)
  }
}

impl<T: Deserialize> Deserialize for Box<T> {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<Box<T>, Error> {
    let value = <T as Deserialize>::deserialize(decoder)?;
    match Box::new(value) {
      Result::Ok(boxed) => Result::Ok(boxed),
      Result::Err(_) => Result::Err(decoder.error(
        ErrorKind::AllocationFailed,
        "failed to allocate boxed value",
      )),
    }
  }
}

impl<T: Serialize + ?Sized> Serialize for *T {
  func serialize<S: Serializer>(self: **T, serializer: *mut S) -> Result<(), Error> {
    <T as Serialize>::serialize(*self, serializer)
  }
}
