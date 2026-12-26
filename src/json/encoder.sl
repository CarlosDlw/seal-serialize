//! Strict RFC 8259 JSON encoder.
//!
//! The encoder appends to an owned `String`. More-specific escape and number
//! writers avoid intermediate allocations, and float formatting streams through
//! the standard formatter directly into the output buffer. Every growth step
//! uses fallible allocation and maps failure to `AllocationFailed`.

module json;

use error::Error;
use error::ErrorKind;
use limits::Limits;
use ser::Serialize;
use ser::Serializer;
use std::fmt::Formatter;
use std::io::Write;
use std::io::WriteError;
use std::option::Option;
use std::result::Result;
use std::str::from_utf8;
use std::string::String;

/// Writes formatted float text into an encoder buffer.
struct FloatSink {
  encoder: *mut Encoder,
  allocation_failed: bool,
}

impl Write for FloatSink {
  func write(self: *mut FloatSink, bytes: *[u8]) -> Result<usize, WriteError> {
    match from_utf8(bytes) {
      Option::Some(text) => match (*self).encoder.push_text(text) {
        Result::Ok(()) => Result::Ok(bytes.len()),
        Result::Err(_) => {
          (*self).allocation_failed = true;
          Result::Err(WriteError::Failed(1))
        }
      },
      Option::None => Result::Err(WriteError::Failed(2)),
    }
  }
}

/// Owns a JSON output buffer and one-value encoding state.
///
/// Create with `new` or `with_limits`, call `encode` once, then consume the
/// encoder with `into_string`. Reusing an encoder after a value or after a
/// failure returns `InvalidState`.
public struct Encoder {
  buffer: String,
  limits: Limits,
  wrote: bool,
  failed: bool,
}

impl Encoder {
  /// Creates an encoder with the default limits and an empty buffer.
  public func new() -> Encoder {
    Encoder::with_limits(Limits::new())
  }

  /// Creates an encoder with explicit limits.
  public func with_limits(limits: Limits) -> Encoder {
    Encoder {
      buffer: String::new(),
      limits: limits,
      wrote: false,
      failed: false,
    }
  }

  /// Encodes one value into the encoder's buffer.
  ///
  /// The encoder accepts one complete value. A second call or a call after a
  /// failed value returns `ErrorKind::InvalidState`.
  public func encode<T: Serialize + ?Sized>(
    self: *mut Encoder,
    value: *T,
  ) -> Result<(), Error> {
    if (*self).wrote || (*self).failed {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "encoder already holds a value or a failed value",
      ));
    }
    (*self).failed = true;
    match <T as Serialize>::serialize(value, self) {
      Result::Ok(()) => {
        (*self).failed = false;
        (*self).wrote = true;
        Result::Ok(())
      }
      Result::Err(error) => Result::Err(error),
    }
  }

  /// Consumes the encoder and returns the encoded JSON text.
  ///
  /// Returns `ErrorKind::InvalidState` when no value was encoded or the last
  /// encoding attempt failed.
  public func into_string(self: Encoder) -> Result<String, Error> {
    if self.failed || !self.wrote {
      return Result::Err(Error::with_message(
        ErrorKind::InvalidState,
        "encoder has no completed JSON value",
      ));
    }
    Result::Ok(self.buffer)
  }

  /// Builds an error at the current output position.
  func make_error(self: *Encoder, kind: ErrorKind, message: *str) -> Error {
    (*self).make_error_at(kind, (*self).buffer.len(), message)
  }

  /// Builds an error at an explicit output byte offset.
  func make_error_at(self: *Encoder, kind: ErrorKind, offset: usize, message: *str) -> Error {
    Error::with_context(
      kind,
      offset,
      Option::None,
      Option::None,
      Option::None,
      Option::Some(message),
    )
  }

  /// Counts decimal digits in an unsigned integer, including zero.
  func unsigned_digits(value: u128) -> usize {
    if value == 0u128 {
      return 1usize;
    }
    let mut count = 0usize;
    let mut remaining = value;
    while remaining > 0u128 {
      remaining /= 10u128;
      count += 1usize;
    }
    count
  }

  /// Writes a signed integer when its token fits `max_number_bytes`.
  func write_signed_number(self: *mut Encoder, value: i128) -> Result<(), Error> {
    let magnitude = if value < 0 {
      0u128.wrapping_sub(value as u128)
    } else {
      value as u128
    };
    let digits = Encoder::unsigned_digits(magnitude);
    let token_length = if value < 0 { digits + 1usize } else { digits };
    if token_length > (*self).limits.max_number_bytes {
      return Result::Err((*self).make_error_at(
        ErrorKind::LengthLimit,
        (*self).buffer.len(),
        "number exceeds max_number_bytes",
      ));
    }
    (*self).push_signed(value)
  }

  /// Writes an unsigned integer when its token fits `max_number_bytes`.
  func write_unsigned_number(self: *mut Encoder, value: u128) -> Result<(), Error> {
    let token_length = Encoder::unsigned_digits(value);
    if token_length > (*self).limits.max_number_bytes {
      return Result::Err((*self).make_error_at(
        ErrorKind::LengthLimit,
        (*self).buffer.len(),
        "number exceeds max_number_bytes",
      ));
    }
    (*self).push_unsigned(value)
  }

  /// Writes a formatted float when its token fits `max_number_bytes`.
  func write_float_number(self: *mut Encoder, value: f64, bits: usize) -> Result<(), Error> {
    let start = (*self).buffer.len();
    (*self).push_float(value, bits)?;
    if (*self).buffer.len() - start > (*self).limits.max_number_bytes {
      return Result::Err((*self).make_error_at(
        ErrorKind::LengthLimit,
        start,
        "number exceeds max_number_bytes",
      ));
    }
    Result::Ok(())
  }

  /// Appends UTF-8 text fallibly.
  func push_text(self: *mut Encoder, text: *str) -> Result<(), Error> {
    match (*self).buffer.try_push_str(text) {
      Result::Ok(()) => Result::Ok(()),
      Result::Err(_) => Result::Err((*self).make_error(
        ErrorKind::AllocationFailed,
        "failed to allocate JSON output",
      )),
    }
  }

  /// Appends one character fallibly.
  func push_char(self: *mut Encoder, value: char) -> Result<(), Error> {
    match (*self).buffer.try_push(value) {
      Result::Ok(()) => Result::Ok(()),
      Result::Err(_) => Result::Err((*self).make_error(
        ErrorKind::AllocationFailed,
        "failed to allocate JSON output",
      )),
    }
  }

  /// Appends one unsigned decimal integer without an intermediate string.
  func push_unsigned(self: *mut Encoder, value: u128) -> Result<(), Error> {
    if value == 0u128 {
      return (*self).push_char('0');
    }
    let digits: [char; 10] = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9'];
    let mut reversed: [char; 40] = ['0'; 40];
    let mut count: usize = 0;
    let mut remaining = value;
    while remaining > 0u128 {
      reversed[count] = digits[(remaining % 10u128) as usize];
      remaining /= 10u128;
      count += 1;
    }
    while count > 0usize {
      count -= 1;
      (*self).push_char(reversed[count])?;
    }
    Result::Ok(())
  }

  /// Appends one signed decimal integer without an intermediate string.
  func push_signed(self: *mut Encoder, value: i128) -> Result<(), Error> {
    if value < 0 {
      (*self).push_char('-')?;
      let magnitude = 0u128.wrapping_sub(value as u128);
      return (*self).push_unsigned(magnitude);
    }
    (*self).push_unsigned(value as u128)
  }

  /// Appends one escaped scalar as JSON string content.
  func push_escaped_scalar(self: *mut Encoder, value: char) -> Result<(), Error> {
    let code = value.to_u32();
    if value == '"' {
      return (*self).push_text("\\\"");
    }
    if value == '\\' {
      return (*self).push_text("\\\\");
    }
    if value == '\u{0008}' {
      return (*self).push_text("\\b");
    }
    if value == '\u{000c}' {
      return (*self).push_text("\\f");
    }
    if value == '\n' {
      return (*self).push_text("\\n");
    }
    if value == '\r' {
      return (*self).push_text("\\r");
    }
    if value == '\t' {
      return (*self).push_text("\\t");
    }
    if code < 0x20u32 {
      let hex: [char; 16] = [
        '0', '1', '2', '3', '4', '5', '6', '7',
        '8', '9', 'A', 'B', 'C', 'D', 'E', 'F',
      ];
      (*self).push_text("\\u00")?;
      (*self).push_char(hex[((code >> 4u32) & 0x0fu32) as usize])?;
      return (*self).push_char(hex[(code & 0x0fu32) as usize]);
    }
    (*self).push_char(value)
  }

  /// Appends one string value with JSON escaping and the string byte limit.
  func push_string_value(self: *mut Encoder, value: *str) -> Result<(), Error> {
    if value.len() > (*self).limits.max_string_bytes {
      return Result::Err((*self).make_error(
        ErrorKind::LengthLimit,
        "string exceeds max_string_bytes",
      ));
    }
    (*self).push_char('"')?;
    let bytes = value.as_bytes();
    let length = bytes.len();
    let hex: [char; 16] = [
      '0', '1', '2', '3', '4', '5', '6', '7',
      '8', '9', 'A', 'B', 'C', 'D', 'E', 'F',
    ];
    let mut index: usize = 0;
    let mut segment: usize = 0;
    while index < length {
      let byte = bytes[index];
      let escape_short: *str = if byte == 34u8 {
        "\\\""
      } else if byte == 92u8 {
        "\\\\"
      } else if byte == 8u8 {
        "\\b"
      } else if byte == 12u8 {
        "\\f"
      } else if byte == 10u8 {
        "\\n"
      } else if byte == 13u8 {
        "\\r"
      } else if byte == 9u8 {
        "\\t"
      } else {
        ""
      };
      if escape_short.len() > 0usize {
        if index > segment {
          (*self).push_text(value.slice(segment, index))?;
        }
        (*self).push_text(escape_short)?;
        index += 1;
        segment = index;
      } else if byte < 0x20u8 {
        if index > segment {
          (*self).push_text(value.slice(segment, index))?;
        }
        (*self).push_text("\\u00")?;
        (*self).push_char(hex[(byte >> 4u8) as usize])?;
        (*self).push_char(hex[(byte & 0x0fu8) as usize])?;
        index += 1;
        segment = index;
      } else {
        index += 1;
      }
    }
    if segment < length {
      (*self).push_text(value.slice(segment, length))?;
    }
    (*self).push_char('"')
  }

  /// Formats a float directly into the buffer with the standard shortest
  /// round-trip formatter.
  func push_float(self: *mut Encoder, value: f64, bits: usize) -> Result<(), Error> {
    let mut sink = FloatSink {
      encoder: self,
      allocation_failed: false,
    };
    let mut formatter = Formatter::new(&mut sink);
    match formatter.float(value, bits) {
      Result::Ok(()) => match formatter.finish() {
        Result::Ok(()) => Result::Ok(()),
        Result::Err(_) => (*self).float_write_error(sink.allocation_failed),
      },
      Result::Err(_) => (*self).float_write_error(sink.allocation_failed),
    }
  }

  /// Converts a float formatter failure into a serialization error.
  func float_write_error(self: *Encoder, allocation_failed: bool) -> Result<(), Error> {
    if allocation_failed {
      return Result::Err((*self).make_error(
        ErrorKind::AllocationFailed,
        "failed to allocate JSON output",
      ));
    }
    Result::Err((*self).make_error(
      ErrorKind::InvalidState,
      "float formatting failed",
    ))
  }
}

impl Serializer for Encoder {
  func serialize_bool(self: *mut Encoder, value: bool) -> Result<(), Error> {
    if value {
      (*self).push_text("true")
    } else {
      (*self).push_text("false")
    }
  }

  func serialize_i8(self: *mut Encoder, value: i8) -> Result<(), Error> {
    (*self).write_signed_number(value as i128)
  }

  func serialize_i16(self: *mut Encoder, value: i16) -> Result<(), Error> {
    (*self).write_signed_number(value as i128)
  }

  func serialize_i32(self: *mut Encoder, value: i32) -> Result<(), Error> {
    (*self).write_signed_number(value as i128)
  }

  func serialize_i64(self: *mut Encoder, value: i64) -> Result<(), Error> {
    (*self).write_signed_number(value as i128)
  }

  func serialize_i128(self: *mut Encoder, value: i128) -> Result<(), Error> {
    (*self).write_signed_number(value)
  }

  func serialize_isize(self: *mut Encoder, value: isize) -> Result<(), Error> {
    (*self).write_signed_number(value as i128)
  }

  func serialize_u8(self: *mut Encoder, value: u8) -> Result<(), Error> {
    (*self).write_unsigned_number(value as u128)
  }

  func serialize_u16(self: *mut Encoder, value: u16) -> Result<(), Error> {
    (*self).write_unsigned_number(value as u128)
  }

  func serialize_u32(self: *mut Encoder, value: u32) -> Result<(), Error> {
    (*self).write_unsigned_number(value as u128)
  }

  func serialize_u64(self: *mut Encoder, value: u64) -> Result<(), Error> {
    (*self).write_unsigned_number(value as u128)
  }

  func serialize_u128(self: *mut Encoder, value: u128) -> Result<(), Error> {
    (*self).write_unsigned_number(value)
  }

  func serialize_usize(self: *mut Encoder, value: usize) -> Result<(), Error> {
    (*self).write_unsigned_number(value as u128)
  }

  func serialize_f32(self: *mut Encoder, value: f32) -> Result<(), Error> {
    if !value.is_finite() {
      return Result::Err((*self).make_error(
        ErrorKind::UnsupportedValue,
        "non-finite floats cannot be represented in JSON",
      ));
    }
    (*self).write_float_number(value as f64, 32usize)
  }

  func serialize_f64(self: *mut Encoder, value: f64) -> Result<(), Error> {
    if !value.is_finite() {
      return Result::Err((*self).make_error(
        ErrorKind::UnsupportedValue,
        "non-finite floats cannot be represented in JSON",
      ));
    }
    (*self).write_float_number(value, 64usize)
  }

  func serialize_char(self: *mut Encoder, value: char) -> Result<(), Error> {
    if value.len_utf8() > (*self).limits.max_string_bytes {
      return Result::Err((*self).make_error(
        ErrorKind::LengthLimit,
        "string exceeds max_string_bytes",
      ));
    }
    (*self).push_char('"')?;
    (*self).push_escaped_scalar(value)?;
    (*self).push_char('"')
  }

  func serialize_str(self: *mut Encoder, value: *str) -> Result<(), Error> {
    (*self).push_string_value(value)
  }

  func serialize_unit(self: *mut Encoder) -> Result<(), Error> {
    (*self).push_text("null")
  }

  func serialize_none(self: *mut Encoder) -> Result<(), Error> {
    (*self).push_text("null")
  }

  func serialize_some(self: *mut Encoder) -> Result<(), Error> {
    Result::Ok(())
  }

  func error(self: *Encoder, kind: ErrorKind, message: *str) -> Error {
    (*self).make_error(kind, message)
  }
}
