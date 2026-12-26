//! Serialize and Deserialize for scalar types.
//!
//! Each scalar delegates directly to the matching serializer or decoder method.
//! Floating-point values are passed as-is; the format decides whether it can
//! represent non-finite values.

module impls::scalar;

use de::Decoder;
use de::Deserialize;
use error::Error;
use ser::Serialize;
use ser::Serializer;
use std::result::Result;

impl Serialize for bool {
  func serialize<S: Serializer>(self: *bool, serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_bool(*self)
  }
}

impl Deserialize for bool {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<bool, Error> {
    decoder.decode_bool()
  }
}

impl Serialize for i8 {
  func serialize<S: Serializer>(self: *i8, serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_i8(*self)
  }
}

impl Deserialize for i8 {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<i8, Error> {
    decoder.decode_i8()
  }
}

impl Serialize for i16 {
  func serialize<S: Serializer>(self: *i16, serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_i16(*self)
  }
}

impl Deserialize for i16 {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<i16, Error> {
    decoder.decode_i16()
  }
}

impl Serialize for i32 {
  func serialize<S: Serializer>(self: *i32, serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_i32(*self)
  }
}

impl Deserialize for i32 {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<i32, Error> {
    decoder.decode_i32()
  }
}

impl Serialize for i64 {
  func serialize<S: Serializer>(self: *i64, serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_i64(*self)
  }
}

impl Deserialize for i64 {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<i64, Error> {
    decoder.decode_i64()
  }
}

impl Serialize for i128 {
  func serialize<S: Serializer>(self: *i128, serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_i128(*self)
  }
}

impl Deserialize for i128 {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<i128, Error> {
    decoder.decode_i128()
  }
}

impl Serialize for isize {
  func serialize<S: Serializer>(self: *isize, serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_isize(*self)
  }
}

impl Deserialize for isize {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<isize, Error> {
    decoder.decode_isize()
  }
}

impl Serialize for u8 {
  func serialize<S: Serializer>(self: *u8, serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_u8(*self)
  }
}

impl Deserialize for u8 {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<u8, Error> {
    decoder.decode_u8()
  }
}

impl Serialize for u16 {
  func serialize<S: Serializer>(self: *u16, serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_u16(*self)
  }
}

impl Deserialize for u16 {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<u16, Error> {
    decoder.decode_u16()
  }
}

impl Serialize for u32 {
  func serialize<S: Serializer>(self: *u32, serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_u32(*self)
  }
}

impl Deserialize for u32 {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<u32, Error> {
    decoder.decode_u32()
  }
}

impl Serialize for u64 {
  func serialize<S: Serializer>(self: *u64, serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_u64(*self)
  }
}

impl Deserialize for u64 {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<u64, Error> {
    decoder.decode_u64()
  }
}

impl Serialize for u128 {
  func serialize<S: Serializer>(self: *u128, serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_u128(*self)
  }
}

impl Deserialize for u128 {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<u128, Error> {
    decoder.decode_u128()
  }
}

impl Serialize for usize {
  func serialize<S: Serializer>(self: *usize, serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_usize(*self)
  }
}

impl Deserialize for usize {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<usize, Error> {
    decoder.decode_usize()
  }
}

impl Serialize for f32 {
  func serialize<S: Serializer>(self: *f32, serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_f32(*self)
  }
}

impl Deserialize for f32 {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<f32, Error> {
    decoder.decode_f32()
  }
}

impl Serialize for f64 {
  func serialize<S: Serializer>(self: *f64, serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_f64(*self)
  }
}

impl Deserialize for f64 {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<f64, Error> {
    decoder.decode_f64()
  }
}

impl Serialize for char {
  func serialize<S: Serializer>(self: *char, serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_char(*self)
  }
}

impl Deserialize for char {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<char, Error> {
    decoder.decode_char()
  }
}

impl Serialize for () {
  func serialize<S: Serializer>(self: *(), serializer: *mut S) -> Result<(), Error> {
    let _ = self;
    serializer.serialize_unit()
  }
}

impl Deserialize for () {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<(), Error> {
    decoder.decode_unit()
  }
}
