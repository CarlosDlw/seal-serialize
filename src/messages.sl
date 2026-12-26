//! Fallible diagnostic message builders shared by format decoders.
//!
//! Every builder appends into a fresh `String` with fallible growth. Callers
//! turn a builder failure into `ErrorKind::AllocationFailed`.

module messages;

use std::result::Result;
use std::string::String;

internal func append(text: *mut String, piece: *str) -> Result<(), ()> {
  match (*text).try_push_str(piece) {
    Result::Ok(()) => Result::Ok(()),
    Result::Err(_) => Result::Err(()),
  }
}

internal func two_names(
  prefix: *str,
  first: *str,
  middle: *str,
  second: *str,
  suffix: *str,
) -> Result<String, ()> {
  let mut result = String::new();
  append(&mut result, prefix)?;
  append(&mut result, "\"")?;
  append(&mut result, first)?;
  append(&mut result, "\"")?;
  append(&mut result, middle)?;
  append(&mut result, "\"")?;
  append(&mut result, second)?;
  append(&mut result, "\"")?;
  append(&mut result, suffix)?;
  Result::Ok(result)
}

/// Builds the message for a missing named struct field.
internal func missing_field(struct_name: *str, field_name: *str) -> Result<String, ()> {
  two_names(
    "missing field ",
    field_name,
    " in struct ",
    struct_name,
    "",
  )
}

/// Builds the message for a duplicate named struct field.
internal func duplicate_field(struct_name: *str, field_name: *str) -> Result<String, ()> {
  two_names(
    "duplicate field ",
    field_name,
    " in struct ",
    struct_name,
    "",
  )
}

/// Builds the message for an unknown named struct field.
internal func unknown_field(struct_name: *str, field_name: *str) -> Result<String, ()> {
  two_names(
    "unknown field ",
    field_name,
    " in struct ",
    struct_name,
    "",
  )
}

/// Builds the message for an unknown enum variant.
internal func unknown_variant(enum_name: *str, variant_name: *str) -> Result<String, ()> {
  two_names(
    "unknown variant ",
    variant_name,
    " for enum ",
    enum_name,
    "",
  )
}

/// Builds the message for a variant payload with the wrong shape.
internal func invalid_variant_shape(
  enum_name: *str,
  variant_name: *str,
  expected: *str,
) -> Result<String, ()> {
  let mut result = two_names(
    "variant ",
    variant_name,
    " of enum ",
    enum_name,
    "",
  )?;
  append(&mut result, " requires payload shape ")?;
  append(&mut result, expected)?;
  Result::Ok(result)
}
