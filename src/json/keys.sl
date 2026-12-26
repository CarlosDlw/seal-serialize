//! JSON map-key decoding helpers.
//!
//! JSON object keys are strings. A supported scalar key parses the decoded
//! string with the same canonical grammar as its value form: booleans use
//! `"true"` / `"false"`, integers use strict decimal digits with exact range
//! checks, and characters use one Unicode scalar.

module json;

use error::Error;
use error::ErrorKind;
use std::result::Result;

impl<'a> Decoder<'a> {
  /// Decodes a boolean map key from a JSON string token.
  func decode_bool_key(self: *mut Decoder<'a>) -> Result<bool, Error> {
    let parsed = (*self).parse_string_token(true)?;
    let (text, start) = parsed;
    let view = text.as_str();
    if view == "true" {
      return Result::Ok(true);
    }
    if view == "false" {
      return Result::Ok(false);
    }
    Result::Err((*self).make_error_at(
      ErrorKind::InvalidBool,
      start,
      "invalid boolean map key",
    ))
  }

  /// Validates the integer-key grammar and returns the sign and first digit.
  func integer_key_parts(
    self: *Decoder<'a>,
    text: *str,
    start: usize,
  ) -> Result<(bool, usize), Error> {
    let bytes = text.as_bytes();
    let length = bytes.len();
    if length == 0usize {
      return Result::Err((*self).make_error_at(
        ErrorKind::InvalidNumber,
        start,
        "invalid integer map key",
      ));
    }
    let mut index: usize = 0;
    let mut negative = false;
    if bytes[0] == 45u8 {
      negative = true;
      index = 1usize;
    }
    if index >= length {
      return Result::Err((*self).make_error_at(
        ErrorKind::InvalidNumber,
        start,
        "invalid integer map key",
      ));
    }
    let first = bytes[index];
    if !is_ascii_digit(first) {
      return Result::Err((*self).make_error_at(
        ErrorKind::InvalidNumber,
        start,
        "invalid integer map key",
      ));
    }
    if first == 48u8 && index + 1usize < length {
      return Result::Err((*self).make_error_at(
        ErrorKind::InvalidNumber,
        start,
        "leading zero in integer map key",
      ));
    }
    let mut check = index + 1usize;
    while check < length {
      if !is_ascii_digit(bytes[check]) {
        return Result::Err((*self).make_error_at(
          ErrorKind::InvalidNumber,
          start,
          "invalid integer map key",
        ));
      }
      check += 1usize;
    }
    Result::Ok((negative, index))
  }

  /// Decodes a signed integer map key within the inclusive target range.
  func decode_signed_key_range(
    self: *mut Decoder<'a>,
    minimum: i128,
    maximum: i128,
  ) -> Result<i128, Error> {
    let parsed = (*self).parse_string_token(true)?;
    let (text, start) = parsed;
    let parts = (*self).integer_key_parts(text.as_str(), start)?;
    let (negative, digit_start) = parts;
    let bytes = text.as_str().as_bytes();
    let length = bytes.len();
    let positive_limit: u128 = 170141183460469231731687303715884105727u128;
    let negative_limit: u128 = 170141183460469231731687303715884105728u128;
    let limit = if negative { negative_limit } else { positive_limit };
    let mut magnitude: u128 = 0;
    let mut index = digit_start;
    while index < length {
      let digit = (bytes[index] - 48u8) as u128;
      let multiplied = match magnitude.checked_mul(10u128) {
        std::option::Option::Some(value) => value,
        std::option::Option::None => {
          return Result::Err((*self).make_error_at(
            ErrorKind::NumberOutOfRange,
            start,
            "integer out of range",
          ));
        }
      };
      let next = match multiplied.checked_add(digit) {
        std::option::Option::Some(value) => value,
        std::option::Option::None => {
          return Result::Err((*self).make_error_at(
            ErrorKind::NumberOutOfRange,
            start,
            "integer out of range",
          ));
        }
      };
      if next > limit {
        return Result::Err((*self).make_error_at(
          ErrorKind::NumberOutOfRange,
          start,
          "integer out of range",
        ));
      }
      magnitude = next;
      index += 1usize;
    }
    let value: i128;
    if negative {
      if magnitude == negative_limit {
        value = i128::MIN;
      } else {
        value = -(magnitude as i128);
      }
    } else {
      value = magnitude as i128;
    }
    if value < minimum || value > maximum {
      return Result::Err((*self).make_error_at(
        ErrorKind::NumberOutOfRange,
        start,
        "integer out of range",
      ));
    }
    Result::Ok(value)
  }

  /// Decodes an unsigned integer map key within the inclusive upper bound.
  func decode_unsigned_key_max(
    self: *mut Decoder<'a>,
    maximum: u128,
  ) -> Result<u128, Error> {
    let parsed = (*self).parse_string_token(true)?;
    let (text, start) = parsed;
    let parts = (*self).integer_key_parts(text.as_str(), start)?;
    let (negative, digit_start) = parts;
    if negative {
      return Result::Err((*self).make_error_at(
        ErrorKind::NumberOutOfRange,
        start,
        "unsigned integer cannot be negative",
      ));
    }
    let bytes = text.as_str().as_bytes();
    let length = bytes.len();
    let mut magnitude: u128 = 0;
    let mut index = digit_start;
    while index < length {
      let digit = (bytes[index] - 48u8) as u128;
      let multiplied = match magnitude.checked_mul(10u128) {
        std::option::Option::Some(value) => value,
        std::option::Option::None => {
          return Result::Err((*self).make_error_at(
            ErrorKind::NumberOutOfRange,
            start,
            "integer out of range",
          ));
        }
      };
      let next = match multiplied.checked_add(digit) {
        std::option::Option::Some(value) => value,
        std::option::Option::None => {
          return Result::Err((*self).make_error_at(
            ErrorKind::NumberOutOfRange,
            start,
            "integer out of range",
          ));
        }
      };
      if next > maximum {
        return Result::Err((*self).make_error_at(
          ErrorKind::NumberOutOfRange,
          start,
          "integer out of range",
        ));
      }
      magnitude = next;
      index += 1usize;
    }
    Result::Ok(magnitude)
  }
}
