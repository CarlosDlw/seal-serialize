//! Strict RFC 8259 JSON serialization and deserialization.
//!
//! The module exposes one-value convenience functions (`to_string`, `from_str`,
//! and `from_slice`, each with a `*_with` variant taking explicit `Limits`) and
//! the stateful `Encoder` and `Decoder` types. Decoding accepts leading and
//! trailing JSON whitespace and rejects any other trailing data. Byte input is
//! validated as UTF-8 and reports the first invalid byte as `InvalidUtf8`.
//!
//! Numbers, strings, and floats follow the contract in the implementation plan:
//! strict grammar, exact integer ranges, finite floats with shortest round-trip
//! output, full escape decoding including surrogate pairs, and errors with kind,
//! byte offset, line, and Unicode scalar column.

module json;

use de::Deserialize;
use error::Error;
use error::ErrorKind;
use limits::Limits;
use ser::Serialize;
use std::option::Option;
use std::result::Result;
use std::str::from_utf8_checked;
use std::string::String;

/// Serializes `value` as compact JSON with the default limits.
public func to_string<T: Serialize + ?Sized>(value: *T) -> Result<String, Error> {
  to_string_with(value, Limits::new())
}

/// Serializes `value` as compact JSON with explicit limits.
public func to_string_with<T: Serialize + ?Sized>(
  value: *T,
  limits: Limits,
) -> Result<String, Error> {
  let mut encoder = Encoder::with_limits(limits);
  encoder.encode(value)?;
  encoder.into_string()
}

/// Deserializes one value from UTF-8 JSON text with the default limits.
public func from_str<T: Deserialize>(text: *str) -> Result<T, Error> {
  from_str_with(text, Limits::new())
}

/// Deserializes one value from UTF-8 JSON text with explicit limits.
public func from_str_with<T: Deserialize>(
  text: *str,
  limits: Limits,
) -> Result<T, Error> {
  let mut decoder = Decoder::with_limits(text, limits);
  let value: T = decoder.decode::<T>()?;
  decoder.finish()?;
  Result::Ok(value)
}

/// Deserializes one value from UTF-8 bytes with the default limits.
public func from_slice<T: Deserialize>(bytes: *[u8]) -> Result<T, Error> {
  from_slice_with(bytes, Limits::new())
}

/// Deserializes one value from bytes with explicit limits.
///
/// The whole input is validated as UTF-8 first. An invalid sequence returns
/// `ErrorKind::InvalidUtf8` at the first invalid byte.
public func from_slice_with<T: Deserialize>(
  bytes: *[u8],
  limits: Limits,
) -> Result<T, Error> {
  match from_utf8_checked(bytes) {
    Result::Ok(text) => from_str_with(text, limits),
    Result::Err(error) => {
      let offset = error.valid_up_to();
      let (line, column) = position_in_bytes(bytes, offset);
      Result::Err(Error::with_context(
        ErrorKind::InvalidUtf8,
        offset,
        Option::Some(line),
        Option::Some(column),
        Option::None,
        Option::Some("input is not valid UTF-8"),
      ))
    }
  }
}
