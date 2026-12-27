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
use ser::VariantShape;
use std::fmt::Formatter;
use std::io::Write;
use std::io::WriteError;
use std::option::Option;
use std::result::Result;
use std::str::from_utf8;
use std::string::String;
use std::vec::Vec;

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
  frames: Vec<Frame>,
  started: bool,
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
      frames: Vec::new(),
      started: false,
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
        if !(*self).started || (*self).frames.len() != 0usize {
          return Result::Err((*self).make_error(
            ErrorKind::InvalidState,
            "serialize completed with an incomplete value",
          ));
        }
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

  /// Builds an error at an explicit output byte offset and the current path.
  func make_error_at(self: *Encoder, kind: ErrorKind, offset: usize, message: *str) -> Error {
    let frames = (*self).frames.as_slice();
    let path = match build_path(frames) {
      Result::Ok(path) => path,
      Result::Err(_) => return Error::new(ErrorKind::AllocationFailed),
    };
    let path_arg: Option<*str> = match path.as_ref() {
      Option::Some(text) => Option::Some(text.as_str()),
      Option::None => Option::None,
    };
    Error::with_context(
      kind,
      offset,
      Option::None,
      Option::None,
      path_arg,
      Option::Some(message),
    )
  }

  /// Rejects nesting beyond `max_depth`.
  func check_depth(self: *Encoder) -> Result<(), Error> {
    if (*self).frames.len() >= (*self).limits.max_depth {
      return Result::Err((*self).make_error(
        ErrorKind::DepthLimit,
        "nesting exceeds max_depth",
      ));
    }
    Result::Ok(())
  }

  /// Pushes one frame with fallible growth after checking depth.
  func push_frame(self: *mut Encoder, frame: Frame) -> Result<(), Error> {
    (*self).check_depth()?;
    match (*self).frames.try_push(frame) {
      Result::Ok(()) => Result::Ok(()),
      Result::Err(_) => Result::Err((*self).make_error(
        ErrorKind::AllocationFailed,
        "failed to allocate encoder state",
      )),
    }
  }

  /// Copies the top frame's scalar fields without keeping a borrow.
  func read_top_frame(self: *Encoder) -> (u8, u8, usize, Option<usize>) {
    let frames = (*self).frames.as_slice();
    let frame = &(*frames)[frames.len() - 1usize];
    (
      (*frame).kind,
      (*frame).stage,
      (*frame).count,
      (*frame).declared,
    )
  }

  /// Updates the top frame's scalar state and active segment.
  func write_top_frame(
    self: *mut Encoder,
    stage: u8,
    count: usize,
    segment: Option<PathSegment>,
  ) {
    let frame = match (*self).frames.last_mut() {
      Option::Some(frame) => frame,
      Option::None => return,
    };
    (*frame).stage = stage;
    (*frame).count = count;
    (*frame).segment = segment;
  }

  /// Updates the top frame's stage without changing its segment or count.
  func write_top_stage(self: *mut Encoder, stage: u8) {
    let frame = match (*self).frames.last_mut() {
      Option::Some(frame) => frame,
      Option::None => return,
    };
    (*frame).stage = stage;
  }

  /// Pops the top frame, failing if the frame stack is empty.
  func pop_frame(self: *mut Encoder) -> Result<(), Error> {
    match (*self).frames.pop() {
      Option::Some(_) => Result::Ok(()),
      Option::None => Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "encoder frame stack is empty",
      )),
    }
  }

  /// Writes any parent separator and returns whether the next value is a map
  /// key. Updates the parent frame state for the value that follows.
  func begin_value(self: *mut Encoder) -> Result<bool, Error> {
    if (*self).frames.len() == 0usize {
      if (*self).started {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "encoder already wrote a root value",
        ));
      }
      (*self).started = true;
      return Result::Ok(false);
    }
    let info = (*self).read_top_frame();
    let (kind, stage, count, declared) = info;
    if kind == FRAME_OPTION {
      if stage != STAGE_E_OPTION_EXPECT {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "option payload is not expected here",
        ));
      }
      (*self).write_top_stage(STAGE_E_OPTION_AFTER);
      return Result::Ok(false);
    }
    if kind == FRAME_SEQ {
      match declared {
        Option::Some(len) => {
          if count >= len {
            return Result::Err((*self).make_error(
              ErrorKind::InvalidState,
              "sequence declares a smaller element count",
            ));
          }
        }
        Option::None => {
          if count >= (*self).limits.max_collection {
            return Result::Err((*self).make_error(
              ErrorKind::LengthLimit,
              "collection exceeds max_collection",
            ));
          }
        }
      }
      if count > 0usize {
        (*self).push_char(',')?;
      }
      (*self).write_top_frame(
        stage,
        count + 1usize,
        Option::Some(PathSegment::Index(count)),
      );
      return Result::Ok(false);
    }
    if kind == FRAME_MAP {
      if stage == STAGE_E_MAP_KEY {
        match declared {
          Option::Some(len) => {
            if count >= len {
              return Result::Err((*self).make_error(
                ErrorKind::InvalidState,
                "map declares a smaller entry count",
              ));
            }
          }
          Option::None => {
            if count >= (*self).limits.max_collection {
              return Result::Err((*self).make_error(
                ErrorKind::LengthLimit,
                "collection exceeds max_collection",
              ));
            }
          }
        }
        if count > 0usize {
          (*self).push_char(',')?;
        }
        (*self).write_top_frame(
          STAGE_E_MAP_VALUE,
          count + 1usize,
          Option::Some(PathSegment::MapKey(count)),
        );
        return Result::Ok(true);
      }
      if stage == STAGE_E_MAP_VALUE {
        (*self).push_char(':')?;
        (*self).write_top_frame(
          STAGE_E_MAP_KEY,
          count,
          Option::Some(PathSegment::MapValue(count - 1usize)),
        );
        return Result::Ok(false);
      }
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "map framing is in an invalid state",
      ));
    }
    if kind == FRAME_STRUCT {
      if stage != STAGE_E_STRUCT_VALUE {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "struct value has no preceding field name",
        ));
      }
      (*self).push_char(':')?;
      (*self).write_top_stage(STAGE_E_STRUCT_FIELD);
      return Result::Ok(false);
    }
    if kind == FRAME_VARIANT {
      if stage != STAGE_E_VARIANT_NEWTYPE_EXPECT {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "variant does not accept a standalone payload value",
        ));
      }
      (*self).write_top_stage(STAGE_E_VARIANT_AFTER);
      return Result::Ok(false);
    }
    Result::Err((*self).make_error(
      ErrorKind::InvalidState,
      "encoder frame is in an invalid state",
    ))
  }

  /// Writes one integer token as a quoted JSON map key.
  func write_key_signed(self: *mut Encoder, value: i128) -> Result<(), Error> {
    let magnitude = if value < 0 {
      0u128.wrapping_sub(value as u128)
    } else {
      value as u128
    };
    let digits = Encoder::unsigned_digits(magnitude);
    let token_length = if value < 0 { digits + 1usize } else { digits };
    if token_length > (*self).limits.max_string_bytes {
      return Result::Err((*self).make_error(
        ErrorKind::LengthLimit,
        "map key exceeds max_string_bytes",
      ));
    }
    (*self).push_char('"')?;
    (*self).push_signed(value)?;
    (*self).push_char('"')
  }

  /// Writes one unsigned integer token as a quoted JSON map key.
  func write_key_unsigned(self: *mut Encoder, value: u128) -> Result<(), Error> {
    let token_length = Encoder::unsigned_digits(value);
    if token_length > (*self).limits.max_string_bytes {
      return Result::Err((*self).make_error(
        ErrorKind::LengthLimit,
        "map key exceeds max_string_bytes",
      ));
    }
    (*self).push_char('"')?;
    (*self).push_unsigned(value)?;
    (*self).push_char('"')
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
  ///
  /// Negative zero is emitted as `-0.0` so the sign survives a JSON text
  /// round-trip and the parsed value keeps the float category.
  func write_float_number(self: *mut Encoder, value: f64, bits: usize) -> Result<(), Error> {
    let start = (*self).buffer.len();
    let negative_zero = if bits == 32usize {
      value == 0.0 && (value as f32).to_bits() == 0x80000000u32
    } else {
      value == 0.0 && value.to_bits() == 0x8000000000000000u64
    };
    if negative_zero {
      (*self).push_text("-0.0")?;
    } else {
      (*self).push_float(value, bits)?;
    }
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
    let is_key = (*self).begin_value()?;
    if is_key {
      if value {
        return (*self).push_string_value("true");
      }
      return (*self).push_string_value("false");
    }
    if value {
      (*self).push_text("true")
    } else {
      (*self).push_text("false")
    }
  }

  func serialize_i8(self: *mut Encoder, value: i8) -> Result<(), Error> {
    let is_key = (*self).begin_value()?;
    if is_key {
      return (*self).write_key_signed(value as i128);
    }
    (*self).write_signed_number(value as i128)
  }

  func serialize_i16(self: *mut Encoder, value: i16) -> Result<(), Error> {
    let is_key = (*self).begin_value()?;
    if is_key {
      return (*self).write_key_signed(value as i128);
    }
    (*self).write_signed_number(value as i128)
  }

  func serialize_i32(self: *mut Encoder, value: i32) -> Result<(), Error> {
    let is_key = (*self).begin_value()?;
    if is_key {
      return (*self).write_key_signed(value as i128);
    }
    (*self).write_signed_number(value as i128)
  }

  func serialize_i64(self: *mut Encoder, value: i64) -> Result<(), Error> {
    let is_key = (*self).begin_value()?;
    if is_key {
      return (*self).write_key_signed(value as i128);
    }
    (*self).write_signed_number(value as i128)
  }

  func serialize_i128(self: *mut Encoder, value: i128) -> Result<(), Error> {
    let is_key = (*self).begin_value()?;
    if is_key {
      return (*self).write_key_signed(value);
    }
    (*self).write_signed_number(value)
  }

  func serialize_isize(self: *mut Encoder, value: isize) -> Result<(), Error> {
    let is_key = (*self).begin_value()?;
    if is_key {
      return (*self).write_key_signed(value as i128);
    }
    (*self).write_signed_number(value as i128)
  }

  func serialize_u8(self: *mut Encoder, value: u8) -> Result<(), Error> {
    let is_key = (*self).begin_value()?;
    if is_key {
      return (*self).write_key_unsigned(value as u128);
    }
    (*self).write_unsigned_number(value as u128)
  }

  func serialize_u16(self: *mut Encoder, value: u16) -> Result<(), Error> {
    let is_key = (*self).begin_value()?;
    if is_key {
      return (*self).write_key_unsigned(value as u128);
    }
    (*self).write_unsigned_number(value as u128)
  }

  func serialize_u32(self: *mut Encoder, value: u32) -> Result<(), Error> {
    let is_key = (*self).begin_value()?;
    if is_key {
      return (*self).write_key_unsigned(value as u128);
    }
    (*self).write_unsigned_number(value as u128)
  }

  func serialize_u64(self: *mut Encoder, value: u64) -> Result<(), Error> {
    let is_key = (*self).begin_value()?;
    if is_key {
      return (*self).write_key_unsigned(value as u128);
    }
    (*self).write_unsigned_number(value as u128)
  }

  func serialize_u128(self: *mut Encoder, value: u128) -> Result<(), Error> {
    let is_key = (*self).begin_value()?;
    if is_key {
      return (*self).write_key_unsigned(value);
    }
    (*self).write_unsigned_number(value)
  }

  func serialize_usize(self: *mut Encoder, value: usize) -> Result<(), Error> {
    let is_key = (*self).begin_value()?;
    if is_key {
      return (*self).write_key_unsigned(value as u128);
    }
    (*self).write_unsigned_number(value as u128)
  }

  func serialize_f32(self: *mut Encoder, value: f32) -> Result<(), Error> {
    let is_key = (*self).begin_value()?;
    if is_key {
      return Result::Err((*self).make_error(
        ErrorKind::UnsupportedMapKey,
        "float map keys are not supported in JSON",
      ));
    }
    if !value.is_finite() {
      return Result::Err((*self).make_error(
        ErrorKind::UnsupportedValue,
        "non-finite floats cannot be represented in JSON",
      ));
    }
    (*self).write_float_number(value as f64, 32usize)
  }

  func serialize_f64(self: *mut Encoder, value: f64) -> Result<(), Error> {
    let is_key = (*self).begin_value()?;
    if is_key {
      return Result::Err((*self).make_error(
        ErrorKind::UnsupportedMapKey,
        "float map keys are not supported in JSON",
      ));
    }
    if !value.is_finite() {
      return Result::Err((*self).make_error(
        ErrorKind::UnsupportedValue,
        "non-finite floats cannot be represented in JSON",
      ));
    }
    (*self).write_float_number(value, 64usize)
  }

  func serialize_char(self: *mut Encoder, value: char) -> Result<(), Error> {
    let _ = (*self).begin_value()?;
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
    let _ = (*self).begin_value()?;
    (*self).push_string_value(value)
  }

  func serialize_unit(self: *mut Encoder) -> Result<(), Error> {
    let is_key = (*self).begin_value()?;
    if is_key {
      return Result::Err((*self).make_error(
        ErrorKind::UnsupportedMapKey,
        "unit map keys are not supported in JSON",
      ));
    }
    (*self).push_text("null")
  }

  func serialize_none(self: *mut Encoder) -> Result<(), Error> {
    let is_key = (*self).begin_value()?;
    if is_key {
      return Result::Err((*self).make_error(
        ErrorKind::UnsupportedMapKey,
        "option map keys are not supported in JSON",
      ));
    }
    (*self).check_depth()?;
    (*self).push_text("null")
  }

  func serialize_some(self: *mut Encoder) -> Result<(), Error> {
    let is_key = (*self).begin_value()?;
    if is_key {
      return Result::Err((*self).make_error(
        ErrorKind::UnsupportedMapKey,
        "option map keys are not supported in JSON",
      ));
    }
    (*self).push_frame(make_frame(
      FRAME_OPTION,
      Option::None,
      STAGE_E_OPTION_EXPECT,
      VariantShape::Unit,
    ))
  }

  func serialize_some_end(self: *mut Encoder) -> Result<(), Error> {
    let frame = match (*self).frames.last_mut() {
      Option::Some(frame) => frame,
      Option::None => {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "option payload has no open frame",
        ));
      }
    };
    if (*frame).kind != FRAME_OPTION || (*frame).stage != STAGE_E_OPTION_AFTER {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "option payload is incomplete",
      ));
    }
    (*self).pop_frame()
  }

  func serialize_seq(self: *mut Encoder, len: Option<usize>) -> Result<(), Error> {
    let is_key = (*self).begin_value()?;
    if is_key {
      return Result::Err((*self).make_error(
        ErrorKind::UnsupportedMapKey,
        "sequence map keys are not supported in JSON",
      ));
    }
    match len {
      Option::Some(count) => {
        if count > (*self).limits.max_collection {
          return Result::Err((*self).make_error(
            ErrorKind::LengthLimit,
            "collection exceeds max_collection",
          ));
        }
      }
      Option::None => {}
    }
    (*self).push_frame(make_frame(
      FRAME_SEQ,
      len,
      0u8,
      VariantShape::Unit,
    ))?;
    (*self).push_char('[')
  }

  func serialize_seq_end(self: *mut Encoder) -> Result<(), Error> {
    let frame = match (*self).frames.last_mut() {
      Option::Some(frame) => frame,
      Option::None => {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "no sequence is open",
        ));
      }
    };
    if (*frame).kind != FRAME_SEQ {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "open frame is not a sequence",
      ));
    }
    let count = (*frame).count;
    match (*frame).declared {
      Option::Some(len) => {
        if count != len {
          return Result::Err((*self).make_error(
            ErrorKind::InvalidState,
            "sequence element count does not match its declaration",
          ));
        }
      }
      Option::None => {}
    }
    (*self).push_char(']')?;
    (*self).pop_frame()
  }

  func serialize_map(self: *mut Encoder, len: Option<usize>) -> Result<(), Error> {
    let is_key = (*self).begin_value()?;
    if is_key {
      return Result::Err((*self).make_error(
        ErrorKind::UnsupportedMapKey,
        "map keys are not supported in JSON",
      ));
    }
    match len {
      Option::Some(count) => {
        if count > (*self).limits.max_collection {
          return Result::Err((*self).make_error(
            ErrorKind::LengthLimit,
            "collection exceeds max_collection",
          ));
        }
      }
      Option::None => {}
    }
    (*self).push_frame(make_frame(
      FRAME_MAP,
      len,
      STAGE_E_MAP_KEY,
      VariantShape::Unit,
    ))?;
    (*self).push_char('{')
  }

  func serialize_map_end(self: *mut Encoder) -> Result<(), Error> {
    let frame = match (*self).frames.last_mut() {
      Option::Some(frame) => frame,
      Option::None => {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "no map is open",
        ));
      }
    };
    if (*frame).kind != FRAME_MAP || (*frame).stage != STAGE_E_MAP_KEY {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "map entry is incomplete",
      ));
    }
    let count = (*frame).count;
    match (*frame).declared {
      Option::Some(len) => {
        if count != len {
          return Result::Err((*self).make_error(
            ErrorKind::InvalidState,
            "map entry count does not match its declaration",
          ));
        }
      }
      Option::None => {}
    }
    (*self).push_char('}')?;
    (*self).pop_frame()
  }

  func serialize_struct(self: *mut Encoder, name: *str, len: usize) -> Result<(), Error> {
    let is_key = (*self).begin_value()?;
    if is_key {
      return Result::Err((*self).make_error(
        ErrorKind::UnsupportedMapKey,
        "struct map keys are not supported in JSON",
      ));
    }
    let _ = name;
    if len > (*self).limits.max_collection {
      return Result::Err((*self).make_error(
        ErrorKind::LengthLimit,
        "collection exceeds max_collection",
      ));
    }
    (*self).push_frame(make_frame(
      FRAME_STRUCT,
      Option::Some(len),
      STAGE_E_STRUCT_FIELD,
      VariantShape::Unit,
    ))?;
    (*self).push_char('{')
  }

  func serialize_struct_field(self: *mut Encoder, name: *str) -> Result<(), Error> {
    if (*self).frames.len() == 0usize {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "no struct is open",
      ));
    }
    let info = (*self).read_top_frame();
    let (kind, stage, count, declared_option) = info;
    if kind != FRAME_STRUCT || stage != STAGE_E_STRUCT_FIELD {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "struct field name is not expected here",
      ));
    }
    let declared = match declared_option {
      Option::Some(value) => value,
      Option::None => 0usize,
    };
    if count >= declared {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "struct declares a smaller field count",
      ));
    }
    if name.len() > (*self).limits.max_string_bytes {
      return Result::Err((*self).make_error(
        ErrorKind::LengthLimit,
        "struct field name exceeds max_string_bytes",
      ));
    }
    let owned = match String::from_str(name) {
      Result::Ok(text) => text,
      Result::Err(_) => {
        return Result::Err((*self).make_error(
          ErrorKind::AllocationFailed,
          "failed to allocate struct field name",
        ));
      }
    };
    (*self).write_top_frame(
      STAGE_E_STRUCT_VALUE,
      count + 1usize,
      Option::Some(PathSegment::Field(owned)),
    );
    if count > 0usize {
      (*self).push_char(',')?;
    }
    (*self).push_string_value(name)
  }

  func serialize_struct_end(self: *mut Encoder) -> Result<(), Error> {
    let frame = match (*self).frames.last_mut() {
      Option::Some(frame) => frame,
      Option::None => {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "no struct is open",
        ));
      }
    };
    if (*frame).kind != FRAME_STRUCT || (*frame).stage != STAGE_E_STRUCT_FIELD {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "struct field value is incomplete",
      ));
    }
    let count = (*frame).count;
    match (*frame).declared {
      Option::Some(len) => {
        if count != len {
          return Result::Err((*self).make_error(
            ErrorKind::InvalidState,
            "struct field count does not match its declaration",
          ));
        }
      }
      Option::None => {}
    }
    (*self).push_char('}')?;
    (*self).pop_frame()
  }

  func serialize_variant(
    self: *mut Encoder,
    enum_name: *str,
    variant_name: *str,
    shape: VariantShape,
    len: usize,
  ) -> Result<(), Error> {
    let _ = enum_name;
    let is_key = (*self).begin_value()?;
    if is_key {
      return Result::Err((*self).make_error(
        ErrorKind::UnsupportedMapKey,
        "variant map keys are not supported in JSON",
      ));
    }
    if variant_name.len() > (*self).limits.max_string_bytes {
      return Result::Err((*self).make_error(
        ErrorKind::LengthLimit,
        "variant name exceeds max_string_bytes",
      ));
    }
    match shape {
      VariantShape::Unit => {
        if len != 0usize {
          return Result::Err((*self).make_error(
            ErrorKind::InvalidState,
            "unit variant length must be zero",
          ));
        }
      }
      VariantShape::Newtype => {
        if len != 1usize {
          return Result::Err((*self).make_error(
            ErrorKind::InvalidState,
            "newtype variant length must be one",
          ));
        }
      }
      VariantShape::Tuple => {
        if len > (*self).limits.max_collection {
          return Result::Err((*self).make_error(
            ErrorKind::LengthLimit,
            "collection exceeds max_collection",
          ));
        }
      }
      VariantShape::Struct => {
        if len > (*self).limits.max_collection {
          return Result::Err((*self).make_error(
            ErrorKind::LengthLimit,
            "collection exceeds max_collection",
          ));
        }
      }
    }
    let stage = match shape {
      VariantShape::Unit => STAGE_E_VARIANT_UNIT,
      VariantShape::Newtype => STAGE_E_VARIANT_NEWTYPE_EXPECT,
      VariantShape::Tuple => STAGE_E_VARIANT_PAYLOAD,
      VariantShape::Struct => STAGE_E_VARIANT_PAYLOAD,
    };
    let owned = match String::from_str(variant_name) {
      Result::Ok(text) => text,
      Result::Err(_) => {
        return Result::Err((*self).make_error(
          ErrorKind::AllocationFailed,
          "failed to allocate variant path",
        ));
      }
    };
    let mut frame = make_frame(FRAME_VARIANT, Option::Some(len), stage, shape);
    frame.segment = Option::Some(PathSegment::Variant(owned));
    (*self).push_frame(frame)?;
    match shape {
      VariantShape::Unit => (*self).push_string_value(variant_name),
      VariantShape::Newtype => {
        (*self).push_char('{')?;
        (*self).push_string_value(variant_name)?;
        (*self).push_char(':')
      }
      VariantShape::Tuple => {
        (*self).push_char('{')?;
        (*self).push_string_value(variant_name)?;
        (*self).push_char(':')?;
        (*self).push_frame(make_frame(
          FRAME_SEQ,
          Option::Some(len),
          0u8,
          VariantShape::Unit,
        ))?;
        (*self).push_char('[')
      }
      VariantShape::Struct => {
        (*self).push_char('{')?;
        (*self).push_string_value(variant_name)?;
        (*self).push_char(':')?;
        (*self).push_frame(make_frame(
          FRAME_STRUCT,
          Option::Some(len),
          STAGE_E_STRUCT_FIELD,
          VariantShape::Unit,
        ))?;
        (*self).push_char('{')
      }
    }
  }

  func serialize_variant_end(self: *mut Encoder) -> Result<(), Error> {
    let length = (*self).frames.len();
    if length == 0usize {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "no variant is open",
      ));
    }
    let frames = (*self).frames.as_slice();
    let top = &(*frames)[length - 1usize];
    if (*top).kind == FRAME_VARIANT {
      if (*top).shape == VariantShape::Unit {
        if (*top).stage != STAGE_E_VARIANT_UNIT {
          return Result::Err((*self).make_error(
            ErrorKind::InvalidState,
            "unit variant is incomplete",
          ));
        }
        return (*self).pop_frame();
      }
      if (*top).shape == VariantShape::Newtype {
        if (*top).stage != STAGE_E_VARIANT_AFTER {
          return Result::Err((*self).make_error(
            ErrorKind::InvalidState,
            "newtype variant payload is incomplete",
          ));
        }
        (*self).push_char('}')?;
        return (*self).pop_frame();
      }
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "variant payload container is still open",
      ));
    }
    if length < 2usize {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "open frame is not a variant payload",
      ));
    }
    let parent = &(*frames)[length - 2usize];
    if (*parent).kind != FRAME_VARIANT || (*parent).stage != STAGE_E_VARIANT_PAYLOAD {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "open frame is not a variant payload",
      ));
    }
    if (*top).kind == FRAME_SEQ && (*parent).shape == VariantShape::Tuple {
      let count = (*top).count;
      let declared = match (*top).declared {
        Option::Some(len) => len,
        Option::None => 0usize,
      };
      if count != declared {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "tuple variant element count does not match its declaration",
        ));
      }
      (*self).push_char(']')?;
      (*self).pop_frame()?;
      (*self).push_char('}')?;
      return (*self).pop_frame();
    }
    if (*top).kind == FRAME_STRUCT && (*parent).shape == VariantShape::Struct {
      if (*top).stage != STAGE_E_STRUCT_FIELD {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "struct variant field is incomplete",
        ));
      }
      let count = (*top).count;
      let declared = match (*top).declared {
        Option::Some(len) => len,
        Option::None => 0usize,
      };
      if count != declared {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "struct variant field count does not match its declaration",
        ));
      }
      (*self).push_char('}')?;
      (*self).pop_frame()?;
      (*self).push_char('}')?;
      return (*self).pop_frame();
    }
    Result::Err((*self).make_error(
      ErrorKind::InvalidState,
      "open frame is not a variant payload",
    ))
  }

  func error(self: *Encoder, kind: ErrorKind, message: *str) -> Error {
    (*self).make_error(kind, message)
  }
}
