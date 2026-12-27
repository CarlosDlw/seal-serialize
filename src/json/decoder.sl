//! Strict RFC 8259 JSON decoder.
//!
//! The decoder scans a borrowed UTF-8 input without copying it. Scalar parsing
//! enforces the JSON grammar, exact integer ranges, finite floating-point
//! results, string escape rules including surrogate pairs, and the configured
//! limits. Errors carry a zero-based byte offset, 1-based line and Unicode
//! scalar column, and a stable error kind.

module json;

use de::Deserialize;
use de::FieldName;
use de::ValueVisitor;
use error::Error;
use error::ErrorKind;
use limits::Limits;
use ser::VariantShape;
use std::option::Option;
use std::result::Result;
use std::string::String;
use std::vec::Vec;

/// Computes a 1-based line and Unicode scalar column for a byte offset.
///
/// Bytes before `offset` are counted; continuation bytes do not advance the
/// column. A line feed starts a new line. Offsets past the end clamp to the
/// end. The prefix is valid UTF-8 for valid inputs; invalid byte input still
/// gets a deterministic position.
func position_in_bytes(bytes: *[u8], offset: usize) -> (usize, usize) {
  let length = bytes.len();
  let end = if offset > length { length } else { offset };
  let mut line: usize = 1;
  let mut column: usize = 1;
  let mut index: usize = 0;
  while index < end {
    let byte = bytes[index];
    if byte == 10u8 {
      line += 1;
      column = 1;
    } else if (byte & 0xc0u8) != 0x80u8 {
      column += 1;
    }
    index += 1;
  }
  (line, column)
}

/// Returns the numeric value of one hexadecimal digit, if valid.
func json_hex_value(byte: u8) -> Option<u32> {
  if byte >= 48u8 && byte <= 57u8 {
    return Option::Some((byte - 48u8) as u32);
  }
  if byte >= 65u8 && byte <= 70u8 {
    return Option::Some((byte - 55u8) as u32);
  }
  if byte >= 97u8 && byte <= 102u8 {
    return Option::Some((byte - 87u8) as u32);
  }
  Option::None
}

/// Returns whether a byte is an ASCII decimal digit.
func is_ascii_digit(byte: u8) -> bool {
  byte >= 48u8 && byte <= 57u8
}

/// Returns whether a byte can start a valid JSON value token.
func is_json_value_start(byte: u8) -> bool {
  byte == 34u8
    || byte == 45u8
    || byte == 91u8
    || byte == 123u8
    || byte == 116u8
    || byte == 102u8
    || byte == 110u8
    || is_ascii_digit(byte)
}

/// A strict JSON reader over one borrowed UTF-8 input.
///
/// Create with `new` or `with_limits`, call `decode` once, then call `finish`
/// to validate trailing whitespace. Calling `decode` or `finish` out of order,
/// or after a failure, returns `ErrorKind::InvalidState`.
public struct Decoder<'a> {
  input: *'a str,
  position: usize,
  limits: Limits,
  frames: Vec<Frame>,
  started_root: bool,
  decoded: bool,
  failed: bool,
  finished: bool,
}

impl<'a> Decoder<'a> {
  /// Creates a decoder over `input` with default limits.
  public func new(input: *'a str) -> Decoder<'a> {
    Decoder::with_limits(input, Limits::new())
  }

  /// Creates a decoder over `input` with explicit limits.
  public func with_limits(input: *'a str, limits: Limits) -> Decoder<'a> {
    Decoder {
      input: input,
      position: 0usize,
      limits: limits,
      frames: Vec::new(),
      started_root: false,
      decoded: false,
      failed: false,
      finished: false,
    }
  }

  /// Decodes one value from the current position.
  ///
  /// Leading JSON whitespace is skipped. The decoder accepts one value; call
  /// `finish` to reject trailing data.
  public func decode<T: Deserialize>(self: *mut Decoder<'a>) -> Result<T, Error> {
    if (*self).failed || (*self).decoded || (*self).finished {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "decoder state does not accept another value",
      ));
    }
    (*self).failed = true;
    match <T as Deserialize>::deserialize(self) {
      Result::Ok(value) => {
        if !(*self).started_root || (*self).frames.len() != 0usize {
          return Result::Err((*self).make_error(
            ErrorKind::InvalidState,
            "deserialize completed with an incomplete value",
          ));
        }
        (*self).failed = false;
        (*self).decoded = true;
        Result::Ok(value)
      }
      Result::Err(error) => Result::Err(error),
    }
  }

  /// Validates that only whitespace remains after the decoded value.
  public func finish(self: *mut Decoder<'a>) -> Result<(), Error> {
    if (*self).failed || !(*self).decoded || (*self).finished {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "decoder has no completed value to finish",
      ));
    }
    (*self).failed = true;
    (*self).skip_whitespace();
    let offset = (*self).position;
    if offset < (*self).input.len() {
      (*self).check_token_start()?;
      return Result::Err((*self).make_error_at(
        ErrorKind::TrailingData,
        offset,
        "trailing data after JSON value",
      ));
    }
    (*self).failed = false;
    (*self).finished = true;
    Result::Ok(())
  }

  /// Builds an error at the current byte position.
  func make_error(self: *Decoder<'a>, kind: ErrorKind, message: *str) -> Error {
    (*self).make_error_at(kind, (*self).position, message)
  }

  /// Builds an error at an explicit byte offset.
  func make_error_at(
    self: *Decoder<'a>,
    kind: ErrorKind,
    offset: usize,
    message: *str,
  ) -> Error {
    let (line, column) = position_in_bytes((*self).input.as_bytes(), offset);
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
      Option::Some(line),
      Option::Some(column),
      path_arg,
      Option::Some(message),
    )
  }

  /// Skips RFC 8259 whitespace at the current position.
  func skip_whitespace(self: *mut Decoder<'a>) {
    let bytes = (*self).input.as_bytes();
    let length = bytes.len();
    let mut position = (*self).position;
    while position < length {
      let byte = bytes[position];
      if byte == 32u8 || byte == 9u8 || byte == 10u8 || byte == 13u8 {
        position += 1usize;
      } else {
        break;
      }
    }
    (*self).position = position;
  }

  /// Rejects a byte order mark or a non-JSON whitespace scalar at the
  /// current token start. RFC 8259 accepts only space, tab, LF, and CR.
  func check_token_start(self: *Decoder<'a>) -> Result<(), Error> {
    let offset = (*self).position;
    let input = (*self).input;
    if offset >= input.len() {
      return Result::Ok(());
    }
    let scalar = input.char_at(offset);
    if scalar == '\u{FEFF}' {
      return Result::Err((*self).make_error_at(
        ErrorKind::Syntax,
        offset,
        "byte order mark is not allowed in JSON",
      ));
    }
    if scalar.is_whitespace() {
      return Result::Err((*self).make_error_at(
        ErrorKind::Syntax,
        offset,
        "invalid whitespace character in JSON",
      ));
    }
    Result::Ok(())
  }

  /// Parses one exact literal after the first byte matched it.
  func parse_literal(
    self: *mut Decoder<'a>,
    literal: *str,
    type_message: *str,
    mismatch_kind: ErrorKind,
  ) -> Result<(), Error> {
    let bytes = (*self).input.as_bytes();
    let length = bytes.len();
    let start = (*self).position;
    let expected = literal.as_bytes();
    if start >= length {
      return Result::Err((*self).make_error_at(
        ErrorKind::UnexpectedEnd,
        length,
        "unexpected end of input",
      ));
    }
    if bytes[start] != expected[0] {
      return Result::Err((*self).make_error_at(
        ErrorKind::TypeMismatch,
        start,
        type_message,
      ));
    }
    let mut index: usize = 0;
    while index < expected.len() {
      let at = start + index;
      if at >= length {
        return Result::Err((*self).make_error_at(
          ErrorKind::UnexpectedEnd,
          length,
          "unexpected end of input",
        ));
      }
      if bytes[at] != expected[index] {
        return Result::Err((*self).make_error_at(
          mismatch_kind,
          at,
          "invalid literal",
        ));
      }
      index += 1;
    }
    (*self).position = start + expected.len();
    Result::Ok(())
  }

  /// Parses four hexadecimal digits starting at `start`.
  func parse_hex_quad(self: *Decoder<'a>, start: usize) -> Result<u32, Error> {
    let bytes = (*self).input.as_bytes();
    let length = bytes.len();
    let mut value: u32 = 0;
    let mut index = start;
    let mut count: usize = 0;
    while count < 4usize {
      if index >= length {
        return Result::Err((*self).make_error_at(
          ErrorKind::UnexpectedEnd,
          length,
          "unterminated unicode escape",
        ));
      }
      match json_hex_value(bytes[index]) {
        Option::Some(digit) => {
          value = (value << 4u32) | digit;
        }
        Option::None => {
          return Result::Err((*self).make_error_at(
            ErrorKind::Syntax,
            index,
            "invalid unicode escape",
          ));
        }
      }
      index += 1;
      count += 1;
    }
    Result::Ok(value)
  }

  /// Parses one `\uXXXX` escape, including a surrogate pair when needed.
  ///
  /// `escape_start` is the byte offset of the backslash and `hex_start` is the
  /// byte offset of the first hexadecimal digit. Returns the scalar and the
  /// byte offset after the complete escape sequence.
  func parse_unicode_escape(
    self: *Decoder<'a>,
    escape_start: usize,
    hex_start: usize,
  ) -> Result<(char, usize), Error> {
    let bytes = (*self).input.as_bytes();
    let length = bytes.len();
    let high = (*self).parse_hex_quad(hex_start)?;
    let after_high = hex_start + 4usize;
    if high >= 0xD800u32 && high <= 0xDFFFu32 {
      if high > 0xDBFFu32 {
        return Result::Err((*self).make_error_at(
          ErrorKind::InvalidChar,
          escape_start,
          "lone low surrogate in string",
        ));
      }
      if after_high >= length {
        return Result::Err((*self).make_error_at(
          ErrorKind::UnexpectedEnd,
          length,
          "unterminated surrogate escape",
        ));
      }
      if bytes[after_high] != 92u8
        || after_high + 1usize >= length
        || bytes[after_high + 1usize] != 117u8
      {
        return Result::Err((*self).make_error_at(
          ErrorKind::InvalidChar,
          escape_start,
          "lone high surrogate in string",
        ));
      }
      let low = (*self).parse_hex_quad(after_high + 2usize)?;
      if low < 0xDC00u32 || low > 0xDFFFu32 {
        return Result::Err((*self).make_error_at(
          ErrorKind::InvalidChar,
          escape_start,
          "lone high surrogate in string",
        ));
      }
      let code = 0x10000u32
        + ((high - 0xD800u32) << 10u32)
        + (low - 0xDC00u32);
      match char::try_from(code) {
        Result::Ok(scalar) => return Result::Ok((scalar, after_high + 6usize)),
        Result::Err(_) => {
          return Result::Err((*self).make_error_at(
            ErrorKind::InvalidChar,
            escape_start,
            "invalid unicode scalar in string",
          ));
        }
      }
    }
    match char::try_from(high) {
      Result::Ok(scalar) => Result::Ok((scalar, after_high)),
      Result::Err(_) => Result::Err((*self).make_error_at(
        ErrorKind::InvalidChar,
        escape_start,
        "invalid unicode scalar in string",
      )),
    }
  }

  /// Appends a raw UTF-8 segment to a decoded string, checking its byte limit.
  func append_segment(
    self: *Decoder<'a>,
    result: *mut String,
    total: usize,
    start: usize,
    end: usize,
    token_start: usize,
    enforce_limit: bool,
  ) -> Result<usize, Error> {
    let length = end - start;
    if length == 0usize {
      return Result::Ok(total);
    }
    if enforce_limit && length > (*self).limits.max_string_bytes - total {
      return Result::Err((*self).make_error_at(
        ErrorKind::LengthLimit,
        token_start,
        "string exceeds max_string_bytes",
      ));
    }
    match (*result).try_push_str((*self).input.slice(start, end)) {
      Result::Ok(()) => Result::Ok(total + length),
      Result::Err(_) => Result::Err((*self).make_error_at(
        ErrorKind::AllocationFailed,
        token_start,
        "failed to allocate string",
      )),
    }
  }

  /// Appends one decoded scalar to a decoded string, checking its byte limit.
  func append_scalar(
    self: *Decoder<'a>,
    result: *mut String,
    total: usize,
    value: char,
    token_start: usize,
    enforce_limit: bool,
  ) -> Result<usize, Error> {
    let length = value.len_utf8();
    if enforce_limit && length > (*self).limits.max_string_bytes - total {
      return Result::Err((*self).make_error_at(
        ErrorKind::LengthLimit,
        token_start,
        "string exceeds max_string_bytes",
      ));
    }
    match (*result).try_push(value) {
      Result::Ok(()) => Result::Ok(total + length),
      Result::Err(_) => Result::Err((*self).make_error_at(
        ErrorKind::AllocationFailed,
        token_start,
        "failed to allocate string",
      )),
    }
  }

  /// Parses one JSON string token and returns its text and start offset.
  func parse_string_token(
    self: *mut Decoder<'a>,
    enforce_limit: bool,
  ) -> Result<(String, usize), Error> {
    (*self).skip_whitespace();
    (*self).check_token_start()?;
    let bytes = (*self).input.as_bytes();
    let length = bytes.len();
    let start = (*self).position;
    if start >= length {
      return Result::Err((*self).make_error_at(
        ErrorKind::UnexpectedEnd,
        start,
        "unexpected end of input",
      ));
    }
    if bytes[start] != 34u8 {
      if is_json_value_start(bytes[start]) {
        return Result::Err((*self).make_error_at(
          ErrorKind::TypeMismatch,
          start,
          "expected string",
        ));
      }
      return Result::Err((*self).make_error_at(
        ErrorKind::Syntax,
        start,
        "invalid JSON token",
      ));
    }
    let mut result = String::new();
    let mut total: usize = 0;
    let mut index = start + 1usize;
    let mut segment_start = index;
    while index < length {
      let byte = bytes[index];
      if byte == 34u8 {
        total = (*self).append_segment(
          &mut result,
          total,
          segment_start,
          index,
          start,
          enforce_limit,
        )?;
        let _ = total;
        (*self).position = index + 1usize;
        return Result::Ok((result, start));
      }
      if byte < 0x20u8 {
        return Result::Err((*self).make_error_at(
          ErrorKind::Syntax,
          index,
          "unescaped control character in string",
        ));
      }
      if byte == 92u8 {
        total = (*self).append_segment(
          &mut result,
          total,
          segment_start,
          index,
          start,
          enforce_limit,
        )?;
        let escape_start = index;
        index += 1usize;
        if index >= length {
          return Result::Err((*self).make_error_at(
            ErrorKind::UnexpectedEnd,
            length,
            "unterminated string escape",
          ));
        }
        let escape = bytes[index];
        let scalar: char;
        if escape == 34u8 {
          scalar = '"';
          index += 1usize;
        } else if escape == 92u8 {
          scalar = '\\';
          index += 1usize;
        } else if escape == 47u8 {
          scalar = '/';
          index += 1usize;
        } else if escape == 98u8 {
          scalar = '\u{0008}';
          index += 1usize;
        } else if escape == 102u8 {
          scalar = '\u{000c}';
          index += 1usize;
        } else if escape == 110u8 {
          scalar = '\n';
          index += 1usize;
        } else if escape == 114u8 {
          scalar = '\r';
          index += 1usize;
        } else if escape == 116u8 {
          scalar = '\t';
          index += 1usize;
        } else if escape == 117u8 {
          let parsed = (*self).parse_unicode_escape(escape_start, index + 1usize)?;
          scalar = parsed.0;
          index = parsed.1;
        } else {
          return Result::Err((*self).make_error_at(
            ErrorKind::Syntax,
            index,
            "invalid string escape",
          ));
        }
        total = (*self).append_scalar(
          &mut result,
          total,
          scalar,
          start,
          enforce_limit,
        )?;
        segment_start = index;
      } else {
        index += 1usize;
      }
    }
    Result::Err((*self).make_error_at(
      ErrorKind::UnexpectedEnd,
      length,
      "unterminated string",
    ))
  }

  /// Scans one JSON number token without changing the position.
  ///
  /// Returns the start offset, end offset, and whether the token used fraction
  /// or exponent syntax.
  func scan_number(self: *mut Decoder<'a>) -> Result<(usize, usize, bool), Error> {
    (*self).skip_whitespace();
    (*self).check_token_start()?;
    let bytes = (*self).input.as_bytes();
    let length = bytes.len();
    let start = (*self).position;
    if start >= length {
      return Result::Err((*self).make_error_at(
        ErrorKind::UnexpectedEnd,
        start,
        "unexpected end of input",
      ));
    }
    let first = bytes[start];
    if first != 45u8 && !is_ascii_digit(first) {
      if is_json_value_start(first) {
        return Result::Err((*self).make_error_at(
          ErrorKind::TypeMismatch,
          start,
          "expected number",
        ));
      }
      if first == 43u8 || first == 46u8 || first == 78u8 || first == 73u8 {
        return Result::Err((*self).make_error_at(
          ErrorKind::InvalidNumber,
          start,
          "invalid number",
        ));
      }
      return Result::Err((*self).make_error_at(
        ErrorKind::Syntax,
        start,
        "invalid JSON token",
      ));
    }
    let mut index = start;
    let mut compound = false;
    if first == 45u8 {
      index += 1usize;
      if index >= length {
        return Result::Err((*self).make_error_at(
          ErrorKind::InvalidNumber,
          start,
          "invalid number",
        ));
      }
    }
    let integer_first = bytes[index];
    if integer_first == 48u8 {
      index += 1usize;
      if index < length && is_ascii_digit(bytes[index]) {
        return Result::Err((*self).make_error_at(
          ErrorKind::InvalidNumber,
          index,
          "leading zero in number",
        ));
      }
    } else if integer_first >= 49u8 && integer_first <= 57u8 {
      index += 1usize;
      while index < length && is_ascii_digit(bytes[index]) {
        index += 1usize;
      }
    } else {
      return Result::Err((*self).make_error_at(
        ErrorKind::InvalidNumber,
        index,
        "invalid number",
      ));
    }
    if index < length && bytes[index] == 46u8 {
      compound = true;
      index += 1usize;
      if index >= length || !is_ascii_digit(bytes[index]) {
        return Result::Err((*self).make_error_at(
          ErrorKind::InvalidNumber,
          index,
          "invalid fraction",
        ));
      }
      while index < length && is_ascii_digit(bytes[index]) {
        index += 1usize;
      }
    }
    if index < length && (bytes[index] == 101u8 || bytes[index] == 69u8) {
      compound = true;
      index += 1usize;
      if index < length && (bytes[index] == 43u8 || bytes[index] == 45u8) {
        index += 1usize;
      }
      if index >= length || !is_ascii_digit(bytes[index]) {
        return Result::Err((*self).make_error_at(
          ErrorKind::InvalidNumber,
          index,
          "invalid exponent",
        ));
      }
      while index < length && is_ascii_digit(bytes[index]) {
        index += 1usize;
      }
    }
    if index - start > (*self).limits.max_number_bytes {
      return Result::Err((*self).make_error_at(
        ErrorKind::LengthLimit,
        start,
        "number exceeds max_number_bytes",
      ));
    }
    Result::Ok((start, index, compound))
  }

  /// Scans a number and rejects fraction/exponent syntax when an integer is
  /// required.
  func read_number_token(
    self: *mut Decoder<'a>,
    require_integer: bool,
  ) -> Result<(usize, usize), Error> {
    (*self).skip_whitespace();
    let scanned = (*self).scan_number()?;
    let (start, end, compound) = scanned;
    if require_integer && compound {
      return Result::Err((*self).make_error_at(
        ErrorKind::InvalidNumber,
        start,
        "expected an integer",
      ));
    }
    Result::Ok((start, end))
  }
}

impl<'a> de::Decoder for Decoder<'a> {
  func decode_bool(self: *mut Decoder<'a>) -> Result<bool, Error> {
    let is_key = (*self).prepare_value()?;
    if is_key {
      return (*self).decode_bool_key();
    }
    (*self).skip_whitespace();
    (*self).check_token_start()?;
    let bytes = (*self).input.as_bytes();
    let length = bytes.len();
    let start = (*self).position;
    if start >= length {
      return Result::Err((*self).make_error_at(
        ErrorKind::UnexpectedEnd,
        start,
        "unexpected end of input",
      ));
    }
    let first = bytes[start];
    if first == 116u8 {
      (*self).parse_literal("true", "expected boolean", ErrorKind::InvalidBool)?;
      Result::Ok(true)
    } else if first == 102u8 {
      (*self).parse_literal("false", "expected boolean", ErrorKind::InvalidBool)?;
      Result::Ok(false)
    } else if is_json_value_start(first) {
      Result::Err((*self).make_error_at(
        ErrorKind::TypeMismatch,
        start,
        "expected boolean",
      ))
    } else {
      Result::Err((*self).make_error_at(
        ErrorKind::Syntax,
        start,
        "invalid JSON token",
      ))
    }
  }

  func decode_i8(self: *mut Decoder<'a>) -> Result<i8, Error> {
    let is_key = (*self).prepare_value()?;
    if is_key {
      let value = (*self).decode_signed_key_range(i8::MIN as i128, i8::MAX as i128)?;
      return Result::Ok(value as i8);
    }
    let scanned = (*self).read_number_token(true)?;
    let (start, end) = scanned;
    let token = (*self).input.slice(start, end);
    match token.parse::<i8>() {
      Result::Ok(value) => {
        (*self).position = end;
        Result::Ok(value)
      }
      Result::Err(_) => Result::Err((*self).make_error_at(
        ErrorKind::NumberOutOfRange,
        start,
        "integer out of range",
      )),
    }
  }

  func decode_i16(self: *mut Decoder<'a>) -> Result<i16, Error> {
    let is_key = (*self).prepare_value()?;
    if is_key {
      let value = (*self).decode_signed_key_range(i16::MIN as i128, i16::MAX as i128)?;
      return Result::Ok(value as i16);
    }
    let scanned = (*self).read_number_token(true)?;
    let (start, end) = scanned;
    let token = (*self).input.slice(start, end);
    match token.parse::<i16>() {
      Result::Ok(value) => {
        (*self).position = end;
        Result::Ok(value)
      }
      Result::Err(_) => Result::Err((*self).make_error_at(
        ErrorKind::NumberOutOfRange,
        start,
        "integer out of range",
      )),
    }
  }

  func decode_i32(self: *mut Decoder<'a>) -> Result<i32, Error> {
    let is_key = (*self).prepare_value()?;
    if is_key {
      let value = (*self).decode_signed_key_range(i32::MIN as i128, i32::MAX as i128)?;
      return Result::Ok(value as i32);
    }
    let scanned = (*self).read_number_token(true)?;
    let (start, end) = scanned;
    let token = (*self).input.slice(start, end);
    match token.parse::<i32>() {
      Result::Ok(value) => {
        (*self).position = end;
        Result::Ok(value)
      }
      Result::Err(_) => Result::Err((*self).make_error_at(
        ErrorKind::NumberOutOfRange,
        start,
        "integer out of range",
      )),
    }
  }

  func decode_i64(self: *mut Decoder<'a>) -> Result<i64, Error> {
    let is_key = (*self).prepare_value()?;
    if is_key {
      let value = (*self).decode_signed_key_range(i64::MIN as i128, i64::MAX as i128)?;
      return Result::Ok(value as i64);
    }
    let scanned = (*self).read_number_token(true)?;
    let (start, end) = scanned;
    let token = (*self).input.slice(start, end);
    match token.parse::<i64>() {
      Result::Ok(value) => {
        (*self).position = end;
        Result::Ok(value)
      }
      Result::Err(_) => Result::Err((*self).make_error_at(
        ErrorKind::NumberOutOfRange,
        start,
        "integer out of range",
      )),
    }
  }

  func decode_i128(self: *mut Decoder<'a>) -> Result<i128, Error> {
    let is_key = (*self).prepare_value()?;
    if is_key {
      return (*self).decode_signed_key_range(i128::MIN, i128::MAX);
    }
    let scanned = (*self).read_number_token(true)?;
    let (start, end) = scanned;
    let token = (*self).input.slice(start, end);
    match token.parse::<i128>() {
      Result::Ok(value) => {
        (*self).position = end;
        Result::Ok(value)
      }
      Result::Err(_) => Result::Err((*self).make_error_at(
        ErrorKind::NumberOutOfRange,
        start,
        "integer out of range",
      )),
    }
  }

  func decode_isize(self: *mut Decoder<'a>) -> Result<isize, Error> {
    let is_key = (*self).prepare_value()?;
    if is_key {
      let value = (*self).decode_signed_key_range(isize::MIN as i128, isize::MAX as i128)?;
      return Result::Ok(value as isize);
    }
    let scanned = (*self).read_number_token(true)?;
    let (start, end) = scanned;
    let token = (*self).input.slice(start, end);
    match token.parse::<isize>() {
      Result::Ok(value) => {
        (*self).position = end;
        Result::Ok(value)
      }
      Result::Err(_) => Result::Err((*self).make_error_at(
        ErrorKind::NumberOutOfRange,
        start,
        "integer out of range",
      )),
    }
  }

  func decode_u8(self: *mut Decoder<'a>) -> Result<u8, Error> {
    let is_key = (*self).prepare_value()?;
    if is_key {
      let value = (*self).decode_unsigned_key_max(u8::MAX as u128)?;
      return Result::Ok(value as u8);
    }
    let scanned = (*self).read_number_token(true)?;
    let (start, end) = scanned;
    let token = (*self).input.slice(start, end);
    let token_bytes = token.as_bytes();
    if token_bytes[0] == 45u8 {
      return Result::Err((*self).make_error_at(
        ErrorKind::NumberOutOfRange,
        start,
        "unsigned integer cannot be negative",
      ));
    }
    match token.parse::<u8>() {
      Result::Ok(value) => {
        (*self).position = end;
        Result::Ok(value)
      }
      Result::Err(_) => Result::Err((*self).make_error_at(
        ErrorKind::NumberOutOfRange,
        start,
        "integer out of range",
      )),
    }
  }

  func decode_u16(self: *mut Decoder<'a>) -> Result<u16, Error> {
    let is_key = (*self).prepare_value()?;
    if is_key {
      let value = (*self).decode_unsigned_key_max(u16::MAX as u128)?;
      return Result::Ok(value as u16);
    }
    let scanned = (*self).read_number_token(true)?;
    let (start, end) = scanned;
    let token = (*self).input.slice(start, end);
    let token_bytes = token.as_bytes();
    if token_bytes[0] == 45u8 {
      return Result::Err((*self).make_error_at(
        ErrorKind::NumberOutOfRange,
        start,
        "unsigned integer cannot be negative",
      ));
    }
    match token.parse::<u16>() {
      Result::Ok(value) => {
        (*self).position = end;
        Result::Ok(value)
      }
      Result::Err(_) => Result::Err((*self).make_error_at(
        ErrorKind::NumberOutOfRange,
        start,
        "integer out of range",
      )),
    }
  }

  func decode_u32(self: *mut Decoder<'a>) -> Result<u32, Error> {
    let is_key = (*self).prepare_value()?;
    if is_key {
      let value = (*self).decode_unsigned_key_max(u32::MAX as u128)?;
      return Result::Ok(value as u32);
    }
    let scanned = (*self).read_number_token(true)?;
    let (start, end) = scanned;
    let token = (*self).input.slice(start, end);
    let token_bytes = token.as_bytes();
    if token_bytes[0] == 45u8 {
      return Result::Err((*self).make_error_at(
        ErrorKind::NumberOutOfRange,
        start,
        "unsigned integer cannot be negative",
      ));
    }
    match token.parse::<u32>() {
      Result::Ok(value) => {
        (*self).position = end;
        Result::Ok(value)
      }
      Result::Err(_) => Result::Err((*self).make_error_at(
        ErrorKind::NumberOutOfRange,
        start,
        "integer out of range",
      )),
    }
  }

  func decode_u64(self: *mut Decoder<'a>) -> Result<u64, Error> {
    let is_key = (*self).prepare_value()?;
    if is_key {
      let value = (*self).decode_unsigned_key_max(u64::MAX as u128)?;
      return Result::Ok(value as u64);
    }
    let scanned = (*self).read_number_token(true)?;
    let (start, end) = scanned;
    let token = (*self).input.slice(start, end);
    let token_bytes = token.as_bytes();
    if token_bytes[0] == 45u8 {
      return Result::Err((*self).make_error_at(
        ErrorKind::NumberOutOfRange,
        start,
        "unsigned integer cannot be negative",
      ));
    }
    match token.parse::<u64>() {
      Result::Ok(value) => {
        (*self).position = end;
        Result::Ok(value)
      }
      Result::Err(_) => Result::Err((*self).make_error_at(
        ErrorKind::NumberOutOfRange,
        start,
        "integer out of range",
      )),
    }
  }

  func decode_u128(self: *mut Decoder<'a>) -> Result<u128, Error> {
    let is_key = (*self).prepare_value()?;
    if is_key {
      return (*self).decode_unsigned_key_max(u128::MAX);
    }
    let scanned = (*self).read_number_token(true)?;
    let (start, end) = scanned;
    let token = (*self).input.slice(start, end);
    let token_bytes = token.as_bytes();
    if token_bytes[0] == 45u8 {
      return Result::Err((*self).make_error_at(
        ErrorKind::NumberOutOfRange,
        start,
        "unsigned integer cannot be negative",
      ));
    }
    match token.parse::<u128>() {
      Result::Ok(value) => {
        (*self).position = end;
        Result::Ok(value)
      }
      Result::Err(_) => Result::Err((*self).make_error_at(
        ErrorKind::NumberOutOfRange,
        start,
        "integer out of range",
      )),
    }
  }

  func decode_usize(self: *mut Decoder<'a>) -> Result<usize, Error> {
    let is_key = (*self).prepare_value()?;
    if is_key {
      let value = (*self).decode_unsigned_key_max(usize::MAX as u128)?;
      return Result::Ok(value as usize);
    }
    let scanned = (*self).read_number_token(true)?;
    let (start, end) = scanned;
    let token = (*self).input.slice(start, end);
    let token_bytes = token.as_bytes();
    if token_bytes[0] == 45u8 {
      return Result::Err((*self).make_error_at(
        ErrorKind::NumberOutOfRange,
        start,
        "unsigned integer cannot be negative",
      ));
    }
    match token.parse::<usize>() {
      Result::Ok(value) => {
        (*self).position = end;
        Result::Ok(value)
      }
      Result::Err(_) => Result::Err((*self).make_error_at(
        ErrorKind::NumberOutOfRange,
        start,
        "integer out of range",
      )),
    }
  }

  func decode_f32(self: *mut Decoder<'a>) -> Result<f32, Error> {
    let is_key = (*self).prepare_value()?;
    if is_key {
      return Result::Err((*self).make_error(
        ErrorKind::UnsupportedMapKey,
        "float map keys are not supported in JSON",
      ));
    }
    let scanned = (*self).read_number_token(false)?;
    let (start, end) = scanned;
    let token = (*self).input.slice(start, end);
    match token.parse::<f32>() {
      Result::Ok(value) => {
        if !value.is_finite() {
          return Result::Err((*self).make_error_at(
            ErrorKind::NumberOutOfRange,
            start,
            "number is out of range",
          ));
        }
        (*self).position = end;
        Result::Ok(value)
      }
      Result::Err(_) => Result::Err((*self).make_error_at(
        ErrorKind::InvalidNumber,
        start,
        "invalid number",
      )),
    }
  }

  func decode_f64(self: *mut Decoder<'a>) -> Result<f64, Error> {
    let is_key = (*self).prepare_value()?;
    if is_key {
      return Result::Err((*self).make_error(
        ErrorKind::UnsupportedMapKey,
        "float map keys are not supported in JSON",
      ));
    }
    let scanned = (*self).read_number_token(false)?;
    let (start, end) = scanned;
    let token = (*self).input.slice(start, end);
    match token.parse::<f64>() {
      Result::Ok(value) => {
        if !value.is_finite() {
          return Result::Err((*self).make_error_at(
            ErrorKind::NumberOutOfRange,
            start,
            "number is out of range",
          ));
        }
        (*self).position = end;
        Result::Ok(value)
      }
      Result::Err(_) => Result::Err((*self).make_error_at(
        ErrorKind::InvalidNumber,
        start,
        "invalid number",
      )),
    }
  }

  func decode_char(self: *mut Decoder<'a>) -> Result<char, Error> {
    let _ = (*self).prepare_value()?;
    let parsed = (*self).parse_string_token(true)?;
    let (text, start) = parsed;
    let view = text.as_str();
    if view.is_empty() {
      return Result::Err((*self).make_error_at(
        ErrorKind::InvalidChar,
        start,
        "expected a single Unicode scalar value",
      ));
    }
    let scalar = view.char_at(0usize);
    if scalar.len_utf8() != view.len() {
      return Result::Err((*self).make_error_at(
        ErrorKind::InvalidChar,
        start,
        "expected a single Unicode scalar value",
      ));
    }
    Result::Ok(scalar)
  }

  func decode_str(self: *mut Decoder<'a>) -> Result<String, Error> {
    let _ = (*self).prepare_value()?;
    let parsed = (*self).parse_string_token(true)?;
    let (text, start) = parsed;
    let _ = start;
    Result::Ok(text)
  }

  func decode_unit(self: *mut Decoder<'a>) -> Result<(), Error> {
    let is_key = (*self).prepare_value()?;
    if is_key {
      return Result::Err((*self).make_error(
        ErrorKind::UnsupportedMapKey,
        "unit map keys are not supported in JSON",
      ));
    }
    (*self).skip_whitespace();
    (*self).check_token_start()?;
    let bytes = (*self).input.as_bytes();
    let length = bytes.len();
    let start = (*self).position;
    if start >= length {
      return Result::Err((*self).make_error_at(
        ErrorKind::UnexpectedEnd,
        start,
        "unexpected end of input",
      ));
    }
    if bytes[start] == 110u8 {
      (*self).parse_literal("null", "expected null", ErrorKind::Syntax)?;
      return Result::Ok(());
    }
    if is_json_value_start(bytes[start]) {
      return Result::Err((*self).make_error_at(
        ErrorKind::TypeMismatch,
        start,
        "expected null",
      ));
    }
    Result::Err((*self).make_error_at(
      ErrorKind::Syntax,
      start,
      "invalid JSON token",
    ))
  }

  func begin_option(self: *mut Decoder<'a>) -> Result<bool, Error> {
    let is_key = (*self).prepare_value()?;
    if is_key {
      return Result::Err((*self).make_error(
        ErrorKind::UnsupportedMapKey,
        "option map keys are not supported in JSON",
      ));
    }
    (*self).begin_option_after_prepare()
  }

  func end_option(self: *mut Decoder<'a>) -> Result<(), Error> {
    let frame = match (*self).frames.last_mut() {
      Option::Some(frame) => frame,
      Option::None => {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "no option payload is open",
        ));
      }
    };
    if (*frame).kind != FRAME_OPTION || (*frame).stage != STAGE_D_OPTION_AFTER {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "option payload is incomplete",
      ));
    }
    (*self).pop_frame()
  }

  func begin_seq(self: *mut Decoder<'a>) -> Result<(), Error> {
    let is_key = (*self).prepare_value()?;
    if is_key {
      return Result::Err((*self).make_error(
        ErrorKind::UnsupportedMapKey,
        "sequence map keys are not supported in JSON",
      ));
    }
    (*self).begin_seq_after_prepare()
  }

  func seq_has_next(self: *mut Decoder<'a>) -> Result<bool, Error> {
    (*self).advance_seq()
  }

  func end_seq(self: *mut Decoder<'a>) -> Result<(), Error> {
    (*self).finish_seq_frame()
  }

  func begin_map(self: *mut Decoder<'a>) -> Result<(), Error> {
    let is_key = (*self).prepare_value()?;
    if is_key {
      return Result::Err((*self).make_error(
        ErrorKind::UnsupportedMapKey,
        "map keys are not supported in JSON",
      ));
    }
    (*self).begin_map_after_prepare()
  }

  func map_next(self: *mut Decoder<'a>) -> Result<bool, Error> {
    (*self).advance_map()
  }

  func end_map(self: *mut Decoder<'a>) -> Result<(), Error> {
    (*self).finish_map_frame()
  }

  func begin_struct(
    self: *mut Decoder<'a>,
    name: *str,
    len: usize,
  ) -> Result<(), Error> {
    let is_key = (*self).prepare_value()?;
    if is_key {
      return Result::Err((*self).make_error(
        ErrorKind::UnsupportedMapKey,
        "struct map keys are not supported in JSON",
      ));
    }
    (*self).begin_struct_frame(name, len)
  }

  func struct_next_field(self: *mut Decoder<'a>) -> Result<bool, Error> {
    (*self).advance_struct()
  }

  func struct_field_name(self: *mut Decoder<'a>) -> Result<FieldName, Error> {
    (*self).read_struct_field_name()
  }

  func end_struct(self: *mut Decoder<'a>) -> Result<(), Error> {
    (*self).finish_struct_frame()
  }

  func begin_variant(self: *mut Decoder<'a>, enum_name: *str) -> Result<String, Error> {
    let _ = enum_name;
    let is_key = (*self).prepare_value()?;
    if is_key {
      return Result::Err((*self).make_error(
        ErrorKind::UnsupportedMapKey,
        "variant map keys are not supported in JSON",
      ));
    }
    (*self).read_variant_tag()
  }

  func variant_shape(
    self: *mut Decoder<'a>,
    shape: VariantShape,
    len: usize,
  ) -> Result<(), Error> {
    (*self).start_variant_payload(shape, len)
  }

  func end_variant(self: *mut Decoder<'a>) -> Result<(), Error> {
    (*self).finish_variant_frame()
  }

  func skip_value(self: *mut Decoder<'a>) -> Result<(), Error> {
    (*self).skip_one_value()
  }

  func deserialize_any<V: ValueVisitor>(
    self: *mut Decoder<'a>,
    visitor: *mut V,
  ) -> Result<(), Error> {
    let is_key = (*self).prepare_value()?;
    if is_key {
      let parsed = (*self).parse_string_token(true)?;
      return visitor.visit_string(parsed.0);
    }
    (*self).skip_whitespace();
    (*self).check_token_start()?;
    let bytes = (*self).input.as_bytes();
    let length = bytes.len();
    let start = (*self).position;
    if start >= length {
      return Result::Err((*self).make_error_at(
        ErrorKind::UnexpectedEnd,
        start,
        "unexpected end of input",
      ));
    }
    let first = bytes[start];
    if first == 34u8 {
      let parsed = (*self).parse_string_token(true)?;
      return visitor.visit_string(parsed.0);
    }
    if first == 116u8 {
      (*self).parse_literal("true", "expected value", ErrorKind::Syntax)?;
      return visitor.visit_bool(true);
    }
    if first == 102u8 {
      (*self).parse_literal("false", "expected value", ErrorKind::Syntax)?;
      return visitor.visit_bool(false);
    }
    if first == 110u8 {
      (*self).parse_literal("null", "expected value", ErrorKind::Syntax)?;
      return visitor.visit_null();
    }
    if first == 45u8 || is_ascii_digit(first) {
      let scanned = (*self).scan_number()?;
      let (number_start, number_end, compound) = scanned;
      let token = (*self).input.slice(number_start, number_end);
      if compound {
        match token.parse::<f64>() {
          Result::Ok(value) => {
            if !value.is_finite() {
              return Result::Err((*self).make_error_at(
                ErrorKind::NumberOutOfRange,
                number_start,
                "number is out of range",
              ));
            }
            (*self).position = number_end;
            return visitor.visit_f64(value);
          }
          Result::Err(_) => {
            return Result::Err((*self).make_error_at(
              ErrorKind::InvalidNumber,
              number_start,
              "invalid number",
            ));
          }
        }
      }
      if bytes[number_start] == 45u8 {
        match token.parse::<i64>() {
          Result::Ok(value) => {
            (*self).position = number_end;
            return visitor.visit_i64(value);
          }
          Result::Err(_) => {
            return Result::Err((*self).make_error_at(
              ErrorKind::NumberOutOfRange,
              number_start,
              "integer out of range",
            ));
          }
        }
      }
      match token.parse::<i64>() {
        Result::Ok(value) => {
          (*self).position = number_end;
          return visitor.visit_i64(value);
        }
        Result::Err(_) => {}
      }
      match token.parse::<u64>() {
        Result::Ok(value) => {
          (*self).position = number_end;
          return visitor.visit_u64(value);
        }
        Result::Err(_) => {
          return Result::Err((*self).make_error_at(
            ErrorKind::NumberOutOfRange,
            number_start,
            "integer out of range",
          ));
        }
      }
    }
    if first == 91u8 {
      (*self).begin_seq_after_prepare()?;
      visitor.visit_seq(self)?;
      return (*self).finish_seq_frame();
    }
    if first == 123u8 {
      (*self).begin_map_after_prepare()?;
      visitor.visit_map(self)?;
      return (*self).finish_map_frame();
    }
    if first == 43u8 || first == 46u8 || first == 78u8 || first == 73u8 {
      return Result::Err((*self).make_error_at(
        ErrorKind::InvalidNumber,
        start,
        "invalid number",
      ));
    }
    Result::Err((*self).make_error_at(
      ErrorKind::Syntax,
      start,
      "invalid JSON token",
    ))
  }

  func missing_field(
    self: *Decoder<'a>,
    struct_name: *str,
    field_name: *str,
  ) -> Error {
    (*self).missing_field_error(struct_name, field_name)
  }

  func duplicate_field(
    self: *Decoder<'a>,
    struct_name: *str,
    field_name: *str,
  ) -> Error {
    (*self).duplicate_field_error(struct_name, field_name)
  }

  func unknown_field(
    self: *Decoder<'a>,
    struct_name: *str,
    field: *FieldName,
  ) -> Error {
    (*self).unknown_field_error(struct_name, field)
  }

  func unknown_variant(
    self: *Decoder<'a>,
    enum_name: *str,
    variant_name: *str,
  ) -> Error {
    (*self).unknown_variant_error(enum_name, variant_name)
  }

  func invalid_variant_shape(
    self: *Decoder<'a>,
    enum_name: *str,
    variant_name: *str,
    expected: VariantShape,
  ) -> Error {
    (*self).invalid_variant_shape_error(enum_name, variant_name, expected)
  }

  func error(self: *Decoder<'a>, kind: ErrorKind, message: *str) -> Error {
    (*self).make_error(kind, message)
  }
}
