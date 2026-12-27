//! Canonical typed binary serialization and deserialization.
//!
//! The format starts with `SLSB` and major version `1`, writes one tag byte per
//! value, stores integers and float bit patterns in fixed-width little-endian
//! form, and encodes lengths and counts as canonical unsigned LEB128. The
//! convenience functions serialize or deserialize exactly one value; trailing
//! bytes are rejected with `TrailingData`.

module binary;

use de::Deserialize;
use error::Error;
use limits::Limits;
use ser::Serialize;
use std::result::Result;
use std::vec::Vec;

/// Serializes `value` as canonical binary with the default limits.
public func to_bytes<T: Serialize + ?Sized>(value: *T) -> Result<Vec<u8>, Error> {
  to_bytes_with(value, Limits::new())
}

/// Serializes `value` as canonical binary with explicit limits.
public func to_bytes_with<T: Serialize + ?Sized>(
  value: *T,
  limits: Limits,
) -> Result<Vec<u8>, Error> {
  let mut encoder = Encoder::with_limits(limits);
  encoder.encode(value)?;
  encoder.into_bytes()
}

/// Deserializes one value from canonical binary bytes with the default limits.
public func from_bytes<T: Deserialize>(bytes: *[u8]) -> Result<T, Error> {
  from_bytes_with(bytes, Limits::new())
}

/// Deserializes one value from canonical binary bytes with explicit limits.
///
/// The header, one value, and trailing-byte rules are validated before the
/// value is returned.
public func from_bytes_with<T: Deserialize>(
  bytes: *[u8],
  limits: Limits,
) -> Result<T, Error> {
  let mut decoder = Decoder::with_limits(bytes, limits);
  let value: T = decoder.decode::<T>()?;
  decoder.finish()?;
  Result::Ok(value)
}
