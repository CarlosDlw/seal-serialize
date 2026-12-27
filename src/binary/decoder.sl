//! Strict canonical binary decoder.
//!
//! The decoder reads one value from a borrowed byte slice, validates the
//! header, canonical varints, tags, fixed scalar payloads, UTF-8 strings, and
//! option markers, then rejects trailing bytes. Every failure carries a stable
//! kind, byte offset, and structural path.

module binary;

use de::Decoder as DecoderTrait;
use de::Deserialize;
use de::FieldName;
use de::ValueVisitor;
use error::Error;
use error::ErrorKind;
use limits::Limits;
use ser::VariantShape;
use std::option::Option;
use std::result::Result;
use std::str::from_utf8_checked;
use std::string::String;
use std::vec::Vec;

/// A strict binary reader over one borrowed byte slice.
///
/// Create with `new` or `with_limits`, call `decode` once, then call `finish`
/// to reject trailing bytes. Calling `decode` or `finish` out of order, or
/// after a failure, returns `ErrorKind::InvalidState`.
public struct Decoder<'a> {
  input: *'a [u8],
  position: usize,
  limits: Limits,
  frames: Vec<Frame>,
  header_checked: bool,
  started_root: bool,
  decoded: bool,
  failed: bool,
  finished: bool,
}

impl<'a> Decoder<'a> {
  /// Creates a decoder over `input` with default limits.
  public func new(input: *'a [u8]) -> Decoder<'a> {
    Decoder::with_limits(input, Limits::new())
  }

  /// Creates a decoder over `input` with explicit limits.
  public func with_limits(input: *'a [u8], limits: Limits) -> Decoder<'a> {
    Decoder {
      input: input,
      position: 0usize,
      limits: limits,
      frames: Vec::<Frame>::new(),
      header_checked: false,
      started_root: false,
      decoded: false,
      failed: false,
      finished: false,
    }
  }

  /// Decodes one value from the current position.
  ///
  /// The header is validated before the value is read. The decoder accepts one
  /// value; call `finish` to reject trailing bytes.
  public func decode<T: Deserialize>(self: *mut Decoder<'a>) -> Result<T, Error> {
    if (*self).failed || (*self).decoded || (*self).finished {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "decoder state does not accept another value",
      ));
    }
    (*self).failed = true;
    (*self).check_header()?;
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

  /// Validates that no bytes remain after the decoded value.
  public func finish(self: *mut Decoder<'a>) -> Result<(), Error> {
    if (*self).failed || !(*self).decoded || (*self).finished {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "decoder has no completed value to finish",
      ));
    }
    (*self).failed = true;
    let offset = (*self).position;
    if offset < (*self).input.len() {
      return Result::Err((*self).make_error_at(
        ErrorKind::TrailingData,
        offset,
        "trailing data after binary value",
      ));
    }
    (*self).failed = false;
    (*self).finished = true;
    Result::Ok(())
  }

  /// Validates and consumes the magic and version header once.
  func check_header(self: *mut Decoder<'a>) -> Result<(), Error> {
    if (*self).header_checked {
      return Result::Ok(());
    }
    let input = (*self).input;
    let length = input.len();
    let magic = MAGIC;
    let mut index: usize = 0;
    while index < 4usize {
      if index >= length {
        return Result::Err((*self).make_error_at(
          ErrorKind::UnexpectedEnd,
          length,
          "truncated binary header",
        ));
      }
      if input[index] != magic[index] {
        return Result::Err((*self).make_error_at(
          ErrorKind::InvalidMagic,
          index,
          "invalid binary magic",
        ));
      }
      index += 1usize;
    }
    if length < 5usize {
      return Result::Err((*self).make_error_at(
        ErrorKind::UnexpectedEnd,
        length,
        "truncated binary header",
      ));
    }
    if input[4] != FORMAT_VERSION {
      return Result::Err((*self).make_error_at(
        ErrorKind::UnsupportedVersion,
        4usize,
        "unsupported binary format version",
      ));
    }
    (*self).position = 5usize;
    (*self).header_checked = true;
    Result::Ok(())
  }

  /// Builds an error at the current byte position.
  func make_error(self: *Decoder<'a>, kind: ErrorKind, message: *str) -> Error {
    (*self).make_error_at(kind, (*self).position, message)
  }

  /// Builds an error at an explicit byte offset and the current path.
  func make_error_at(
    self: *Decoder<'a>,
    kind: ErrorKind,
    offset: usize,
    message: *str,
  ) -> Error {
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
  func check_depth(self: *Decoder<'a>) -> Result<(), Error> {
    if (*self).frames.len() >= (*self).limits.max_depth {
      return Result::Err((*self).make_error(
        ErrorKind::DepthLimit,
        "nesting exceeds max_depth",
      ));
    }
    Result::Ok(())
  }

  /// Pushes one frame with fallible growth after checking depth.
  func push_frame(self: *mut Decoder<'a>, frame: Frame) -> Result<(), Error> {
    (*self).check_depth()?;
    match (*self).frames.try_push(frame) {
      Result::Ok(()) => Result::Ok(()),
      Result::Err(_) => Result::Err((*self).make_error(
        ErrorKind::AllocationFailed,
        "failed to allocate decoder state",
      )),
    }
  }

  /// Copies the top frame's scalar fields without keeping a borrow.
  func read_top_frame(self: *Decoder<'a>) -> (u8, u8, usize, Option<usize>) {
    let frames = (*self).frames.as_slice();
    let frame = &(*frames)[frames.len() - 1usize];
    (
      (*frame).kind,
      (*frame).stage,
      (*frame).count,
      (*frame).declared,
    )
  }

  /// Updates the top frame's stage without changing its count or segment.
  func write_top_stage(self: *mut Decoder<'a>, stage: u8) {
    let frame = match (*self).frames.last_mut() {
      Option::Some(frame) => frame,
      Option::None => return,
    };
    (*frame).stage = stage;
  }

  /// Pops the top frame, failing when no frame is open.
  func pop_frame(self: *mut Decoder<'a>) -> Result<(), Error> {
    match (*self).frames.pop() {
      Option::Some(_) => Result::Ok(()),
      Option::None => Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "decoder frame stack is empty",
      )),
    }
  }

  /// Validates that one value is expected and updates the parent frame.
  func prepare_value(self: *mut Decoder<'a>) -> Result<(), Error> {
    if (*self).frames.len() == 0usize {
      if (*self).started_root {
        return Result::Err((*self).make_error_at(
          ErrorKind::InvalidState,
          (*self).position,
          "decoder already read a root value",
        ));
      }
      (*self).started_root = true;
      return Result::Ok(());
    }
    let info = (*self).read_top_frame();
    let (kind, stage, count, declared) = info;
    let _ = count;
    let _ = declared;
    if kind == FRAME_OPTION {
      if stage != STAGE_D_OPTION_EXPECT {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "option payload is not expected here",
        ));
      }
      (*self).write_top_stage(STAGE_D_OPTION_AFTER);
      return Result::Ok(());
    }
    if kind == FRAME_SEQ {
      if stage != STAGE_D_SEQ_VALUE_PENDING {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "sequence element is not expected here",
        ));
      }
      (*self).write_top_stage(STAGE_D_SEQ_AFTER);
      return Result::Ok(());
    }
    if kind == FRAME_MAP {
      if stage == STAGE_D_MAP_KEY_PENDING {
        (*self).write_top_stage(STAGE_D_MAP_KEY_IN_PROGRESS);
        return Result::Ok(());
      }
      if stage == STAGE_D_MAP_KEY_IN_PROGRESS {
        let index = match count > 0usize {
          true => count - 1usize,
          false => 0usize,
        };
        (*self).write_top_frame(
          STAGE_D_MAP_AFTER,
          count,
          Option::Some(PathSegment::MapValue(index)),
        );
        return Result::Ok(());
      }
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "map value is not expected here",
      ));
    }
    if kind == FRAME_STRUCT {
      if stage != STAGE_D_STRUCT_VALUE_PENDING {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "struct field value is not expected here",
        ));
      }
      (*self).write_top_stage(STAGE_D_STRUCT_AFTER);
      return Result::Ok(());
    }
    if kind == FRAME_VARIANT {
      if stage != STAGE_D_VARIANT_NEWTYPE_EXPECT {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "variant payload is not expected here",
        ));
      }
      (*self).write_top_stage(STAGE_D_VARIANT_AFTER);
      return Result::Ok(());
    }
    Result::Err((*self).make_error(
      ErrorKind::InvalidState,
      "decoder frame is in an invalid state",
    ))
  }

  /// Consumes the next tag and requires `expected`.
  func read_expected_tag(
    self: *mut Decoder<'a>,
    expected: u8,
    type_message: *str,
  ) -> Result<(), Error> {
    let input = (*self).input;
    let offset = (*self).position;
    if offset >= input.len() {
      return Result::Err((*self).make_error_at(
        ErrorKind::UnexpectedEnd,
        input.len(),
        "unexpected end of input",
      ));
    }
    let tag = input[offset];
    if tag == expected {
      (*self).position = offset + 1usize;
      return Result::Ok(());
    }
    if is_assigned_tag(tag) {
      return Result::Err((*self).make_error_at(
        ErrorKind::TypeMismatch,
        offset,
        type_message,
      ));
    }
    Result::Err((*self).make_error_at(
      ErrorKind::InvalidTag,
      offset,
      "invalid binary tag",
    ))
  }

  /// Reads one unsigned payload byte.
  func read_byte(self: *mut Decoder<'a>) -> Result<u8, Error> {
    let input = (*self).input;
    let offset = (*self).position;
    if offset >= input.len() {
      return Result::Err((*self).make_error_at(
        ErrorKind::UnexpectedEnd,
        input.len(),
        "unexpected end of input",
      ));
    }
    (*self).position = offset + 1usize;
    Result::Ok(input[offset])
  }

  /// Reads a fixed-width little-endian scalar payload into `u128`.
  func read_le(self: *mut Decoder<'a>, width: usize) -> Result<u128, Error> {
    let input = (*self).input;
    let start = (*self).position;
    let length = input.len();
    if width > length - start {
      return Result::Err((*self).make_error_at(
        ErrorKind::UnexpectedEnd,
        length,
        "unexpected end of input",
      ));
    }
    let mut value: u128 = 0;
    let mut index: usize = 0;
    while index < width {
      let byte = input[start + index] as u128;
      value = value | (byte << ((index * 8usize) as u128));
      index += 1usize;
    }
    (*self).position = start + width;
    Result::Ok(value)
  }

  /// Reads one canonical unsigned LEB128 integer no larger than `u64`.
  func read_varint(self: *mut Decoder<'a>) -> Result<u64, Error> {
    let input = (*self).input;
    let length = input.len();
    let start = (*self).position;
    let mut value: u64 = 0;
    let mut index: usize = 0;
    while index < 10usize {
      let offset = (*self).position;
      if offset >= length {
        return Result::Err((*self).make_error_at(
          ErrorKind::InvalidVarint,
          length,
          "truncated binary varint",
        ));
      }
      let byte = input[offset];
      if index == 9usize {
        if byte > 0x01u8 {
          return Result::Err((*self).make_error_at(
            ErrorKind::InvalidVarint,
            offset,
            "overflowing binary varint",
          ));
        }
        if byte == 0u8 {
          return Result::Err((*self).make_error_at(
            ErrorKind::InvalidVarint,
            offset,
            "non-canonical binary varint",
          ));
        }
        value = value | ((byte as u64) << 63u64);
        (*self).position = offset + 1usize;
        return Result::Ok(value);
      }
      value = value | (((byte & 0x7fu8) as u64) << ((index * 7usize) as u64));
      (*self).position = offset + 1usize;
      if (byte & 0x80u8) == 0u8 {
        if index > 0usize && byte == 0u8 {
          return Result::Err((*self).make_error_at(
            ErrorKind::InvalidVarint,
            offset,
            "non-canonical binary varint",
          ));
        }
        return Result::Ok(value);
      }
      index += 1usize;
    }
    Result::Err((*self).make_error_at(
      ErrorKind::InvalidVarint,
      start,
      "invalid binary varint",
    ))
  }

  /// Reads the one-byte payload of an already consumed bool tag.
  func read_bool_payload(self: *mut Decoder<'a>) -> Result<bool, Error> {
    let payload_offset = (*self).position;
    let byte = (*self).read_byte()?;
    if byte == 0u8 {
      return Result::Ok(false);
    }
    if byte == 1u8 {
      return Result::Ok(true);
    }
    Result::Err((*self).make_error_at(
      ErrorKind::InvalidBool,
      payload_offset,
      "invalid bool payload",
    ))
  }

  /// Decodes one boolean value.
  func decode_bool_value(self: *mut Decoder<'a>) -> Result<bool, Error> {
    (*self).prepare_value()?;
    (*self).read_expected_tag(TAG_BOOL, "expected bool")?;
    (*self).read_bool_payload()
  }

  /// Decodes one signed fixed-width payload.
  func decode_signed_value(
    self: *mut Decoder<'a>,
    tag: u8,
    width: usize,
    type_message: *str,
  ) -> Result<u128, Error> {
    (*self).prepare_value()?;
    (*self).read_expected_tag(tag, type_message)?;
    (*self).read_le(width)
  }

  /// Decodes one UTF-8 string payload.
  func decode_string_value(self: *mut Decoder<'a>) -> Result<String, Error> {
    (*self).prepare_value()?;
    (*self).read_expected_tag(TAG_STRING, "expected string")?;
    let length_offset = (*self).position;
    let raw_length = (*self).read_varint()?;
    let length = raw_length as usize;
    if (length as u64) != raw_length {
      return Result::Err((*self).make_error_at(
        ErrorKind::LengthLimit,
        length_offset,
        "string length exceeds target capacity",
      ));
    }
    if length > (*self).limits.max_string_bytes {
      return Result::Err((*self).make_error_at(
        ErrorKind::LengthLimit,
        length_offset,
        "string exceeds max_string_bytes",
      ));
    }
    let input = (*self).input;
    let payload_start = (*self).position;
    if length > input.len() - payload_start {
      return Result::Err((*self).make_error_at(
        ErrorKind::UnexpectedEnd,
        input.len(),
        "unexpected end of input",
      ));
    }
    let payload_end = payload_start + length;
    let bytes = &input[payload_start..payload_end];
    let text = match from_utf8_checked(bytes) {
      Result::Ok(text) => text,
      Result::Err(error) => {
        return Result::Err((*self).make_error_at(
          ErrorKind::InvalidUtf8,
          payload_start + error.valid_up_to(),
          "string is not valid UTF-8",
        ));
      }
    };
    match String::from_str(text) {
      Result::Ok(copied) => {
        (*self).position = payload_end;
        Result::Ok(copied)
      }
      Result::Err(_) => Result::Err((*self).make_error_at(
        ErrorKind::AllocationFailed,
        payload_start,
        "failed to allocate string",
      )),
    }
  }

  /// Builds an error with one extra `.field` segment appended to the path.
  func field_path_error(
    self: *Decoder<'a>,
    kind: ErrorKind,
    field_name: *str,
    message: *str,
  ) -> Error {
    let frames = (*self).frames.as_slice();
    let base = match build_path(frames) {
      Result::Ok(path) => path,
      Result::Err(_) => return Error::new(ErrorKind::AllocationFailed),
    };
    let mut path = String::new();
    match base.as_ref() {
      Option::Some(text) => {
        if append_path_text(&mut path, text.as_str()).is_err() {
          return Error::new(ErrorKind::AllocationFailed);
        }
      }
      Option::None => {}
    }
    if append_path_text(&mut path, ".").is_err() {
      return Error::new(ErrorKind::AllocationFailed);
    }
    if append_path_text(&mut path, field_name).is_err() {
      return Error::new(ErrorKind::AllocationFailed);
    }
    let offset = (*self).position;
    Error::with_context(
      kind,
      offset,
      Option::None,
      Option::None,
      Option::Some(path.as_str()),
      Option::Some(message),
    )
  }

  /// Builds a missing-field error with the field path appended.
  func missing_field_error(
    self: *Decoder<'a>,
    struct_name: *str,
    field_name: *str,
  ) -> Error {
    let message = match messages::missing_field(struct_name, field_name) {
      Result::Ok(text) => text,
      Result::Err(_) => return Error::new(ErrorKind::AllocationFailed),
    };
    (*self).field_path_error(ErrorKind::MissingField, field_name, message.as_str())
  }

  /// Builds a duplicate-field error at the current position.
  func duplicate_field_error(
    self: *Decoder<'a>,
    struct_name: *str,
    field_name: *str,
  ) -> Error {
    let message = match messages::duplicate_field(struct_name, field_name) {
      Result::Ok(text) => text,
      Result::Err(_) => return Error::new(ErrorKind::AllocationFailed),
    };
    (*self).make_error(ErrorKind::DuplicateField, message.as_str())
  }

  /// Builds an unknown-field error at the current field path.
  func unknown_field_error(
    self: *Decoder<'a>,
    struct_name: *str,
    field: *FieldName,
  ) -> Error {
    let name = (*field).name();
    let message = match messages::unknown_field(struct_name, name) {
      Result::Ok(text) => text,
      Result::Err(_) => return Error::new(ErrorKind::AllocationFailed),
    };
    (*self).make_error(ErrorKind::UnknownField, message.as_str())
  }

  /// Builds an unknown-variant error at the current position.
  func unknown_variant_error(
    self: *Decoder<'a>,
    enum_name: *str,
    variant_name: *str,
  ) -> Error {
    let message = match messages::unknown_variant(enum_name, variant_name) {
      Result::Ok(text) => text,
      Result::Err(_) => return Error::new(ErrorKind::AllocationFailed),
    };
    (*self).make_error(ErrorKind::UnknownVariant, message.as_str())
  }

  /// Builds a variant shape mismatch error.
  func invalid_variant_shape_error(
    self: *Decoder<'a>,
    enum_name: *str,
    variant_name: *str,
    expected: VariantShape,
  ) -> Error {
    let message = match messages::invalid_variant_shape(
      enum_name,
      variant_name,
      expected.name(),
    ) {
      Result::Ok(text) => text,
      Result::Err(_) => return Error::new(ErrorKind::AllocationFailed),
    };
    (*self).make_error(ErrorKind::TypeMismatch, message.as_str())
  }
}

impl<'a> DecoderTrait for Decoder<'a> {
  func decode_bool(self: *mut Decoder<'a>) -> Result<bool, Error> {
    (*self).decode_bool_value()
  }

  func decode_i8(self: *mut Decoder<'a>) -> Result<i8, Error> {
    let raw = (*self).decode_signed_value(TAG_I8, 1usize, "expected i8")?;
    Result::Ok(raw as i8)
  }

  func decode_i16(self: *mut Decoder<'a>) -> Result<i16, Error> {
    let raw = (*self).decode_signed_value(TAG_I16, 2usize, "expected i16")?;
    Result::Ok(raw as i16)
  }

  func decode_i32(self: *mut Decoder<'a>) -> Result<i32, Error> {
    let raw = (*self).decode_signed_value(TAG_I32, 4usize, "expected i32")?;
    Result::Ok(raw as i32)
  }

  func decode_i64(self: *mut Decoder<'a>) -> Result<i64, Error> {
    let raw = (*self).decode_signed_value(TAG_I64, 8usize, "expected i64")?;
    Result::Ok(raw as i64)
  }

  func decode_i128(self: *mut Decoder<'a>) -> Result<i128, Error> {
    let raw = (*self).decode_signed_value(TAG_I128, 16usize, "expected i128")?;
    Result::Ok(raw as i128)
  }

  func decode_isize(self: *mut Decoder<'a>) -> Result<isize, Error> {
    (*self).prepare_value()?;
    (*self).read_expected_tag(TAG_ISIZE, "expected isize")?;
    let payload_offset = (*self).position;
    let raw = (*self).read_le(8usize)?;
    let signed = raw as i64;
    let narrowed = signed as isize;
    if (narrowed as i64) != signed {
      return Result::Err((*self).make_error_at(
        ErrorKind::NumberOutOfRange,
        payload_offset,
        "isize payload is out of range for this target",
      ));
    }
    Result::Ok(narrowed)
  }

  func decode_u8(self: *mut Decoder<'a>) -> Result<u8, Error> {
    let raw = (*self).decode_signed_value(TAG_U8, 1usize, "expected u8")?;
    Result::Ok(raw as u8)
  }

  func decode_u16(self: *mut Decoder<'a>) -> Result<u16, Error> {
    let raw = (*self).decode_signed_value(TAG_U16, 2usize, "expected u16")?;
    Result::Ok(raw as u16)
  }

  func decode_u32(self: *mut Decoder<'a>) -> Result<u32, Error> {
    let raw = (*self).decode_signed_value(TAG_U32, 4usize, "expected u32")?;
    Result::Ok(raw as u32)
  }

  func decode_u64(self: *mut Decoder<'a>) -> Result<u64, Error> {
    let raw = (*self).decode_signed_value(TAG_U64, 8usize, "expected u64")?;
    Result::Ok(raw as u64)
  }

  func decode_u128(self: *mut Decoder<'a>) -> Result<u128, Error> {
    (*self).decode_signed_value(TAG_U128, 16usize, "expected u128")
  }

  func decode_usize(self: *mut Decoder<'a>) -> Result<usize, Error> {
    (*self).prepare_value()?;
    (*self).read_expected_tag(TAG_USIZE, "expected usize")?;
    let payload_offset = (*self).position;
    let raw = (*self).read_le(8usize)?;
    let bits = raw as u64;
    let narrowed = bits as usize;
    if (narrowed as u64) != bits {
      return Result::Err((*self).make_error_at(
        ErrorKind::NumberOutOfRange,
        payload_offset,
        "usize payload is out of range for this target",
      ));
    }
    Result::Ok(narrowed)
  }

  func decode_f32(self: *mut Decoder<'a>) -> Result<f32, Error> {
    let raw = (*self).decode_signed_value(TAG_F32, 4usize, "expected f32")?;
    Result::Ok(f32::from_bits(raw as u32))
  }

  func decode_f64(self: *mut Decoder<'a>) -> Result<f64, Error> {
    let raw = (*self).decode_signed_value(TAG_F64, 8usize, "expected f64")?;
    Result::Ok(f64::from_bits(raw as u64))
  }

  func decode_char(self: *mut Decoder<'a>) -> Result<char, Error> {
    (*self).prepare_value()?;
    (*self).read_expected_tag(TAG_CHAR, "expected char")?;
    let payload_offset = (*self).position;
    let raw = (*self).read_le(4usize)?;
    match char::try_from(raw as u32) {
      Result::Ok(value) => Result::Ok(value),
      Result::Err(_) => Result::Err((*self).make_error_at(
        ErrorKind::InvalidChar,
        payload_offset,
        "char payload is not a Unicode scalar value",
      )),
    }
  }

  func decode_str(self: *mut Decoder<'a>) -> Result<String, Error> {
    (*self).decode_string_value()
  }

  func decode_unit(self: *mut Decoder<'a>) -> Result<(), Error> {
    (*self).prepare_value()?;
    (*self).read_expected_tag(TAG_UNIT, "expected unit")
  }

  func begin_option(self: *mut Decoder<'a>) -> Result<bool, Error> {
    (*self).prepare_value()?;
    (*self).check_depth()?;
    let input = (*self).input;
    let offset = (*self).position;
    if offset >= input.len() {
      return Result::Err((*self).make_error_at(
        ErrorKind::UnexpectedEnd,
        input.len(),
        "unexpected end of input",
      ));
    }
    let tag = input[offset];
    if tag == TAG_OPTION_NONE {
      (*self).position = offset + 1usize;
      return Result::Ok(false);
    }
    if tag == TAG_OPTION_SOME {
      (*self).position = offset + 1usize;
      (*self).push_frame(make_frame(
        FRAME_OPTION,
        Option::None,
        STAGE_D_OPTION_EXPECT,
        VariantShape::Unit,
      ))?;
      return Result::Ok(true);
    }
    if is_assigned_tag(tag) {
      return Result::Err((*self).make_error_at(
        ErrorKind::TypeMismatch,
        offset,
        "expected option tag",
      ));
    }
    Result::Err((*self).make_error_at(
      ErrorKind::InvalidTag,
      offset,
      "invalid binary tag",
    ))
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
    (*self).begin_seq_value()
  }

  func seq_has_next(self: *mut Decoder<'a>) -> Result<bool, Error> {
    (*self).advance_seq_value()
  }

  func end_seq(self: *mut Decoder<'a>) -> Result<(), Error> {
    (*self).end_seq_value()
  }

  func begin_map(self: *mut Decoder<'a>) -> Result<(), Error> {
    (*self).begin_map_value()
  }

  func map_next(self: *mut Decoder<'a>) -> Result<bool, Error> {
    (*self).advance_map_value()
  }

  func end_map(self: *mut Decoder<'a>) -> Result<(), Error> {
    (*self).end_map_value()
  }

  func begin_struct(
    self: *mut Decoder<'a>,
    name: *str,
    len: usize,
  ) -> Result<(), Error> {
    (*self).begin_struct_value(name, len)
  }

  func struct_next_field(self: *mut Decoder<'a>) -> Result<bool, Error> {
    (*self).advance_struct_value()
  }

  func struct_field_name(self: *mut Decoder<'a>) -> Result<FieldName, Error> {
    (*self).read_struct_field_name_value()
  }

  func end_struct(self: *mut Decoder<'a>) -> Result<(), Error> {
    (*self).end_struct_value()
  }

  func begin_variant(self: *mut Decoder<'a>, enum_name: *str) -> Result<String, Error> {
    (*self).begin_variant_value(enum_name)
  }

  func variant_shape(
    self: *mut Decoder<'a>,
    shape: VariantShape,
    len: usize,
  ) -> Result<(), Error> {
    (*self).start_variant_shape_value(shape, len)
  }

  func end_variant(self: *mut Decoder<'a>) -> Result<(), Error> {
    (*self).end_variant_value()
  }

  func skip_value(self: *mut Decoder<'a>) -> Result<(), Error> {
    (*self).skip_one_value()
  }

  func deserialize_any<V: ValueVisitor>(
    self: *mut Decoder<'a>,
    visitor: *mut V,
  ) -> Result<(), Error> {
    (*self).prepare_value()?;
    let input = (*self).input;
    let tag_offset = (*self).position;
    if tag_offset >= input.len() {
      return Result::Err((*self).make_error_at(
        ErrorKind::UnexpectedEnd,
        input.len(),
        "unexpected end of input",
      ));
    }
    let tag = input[tag_offset];
    if !is_assigned_tag(tag) {
      return Result::Err((*self).make_error_at(
        ErrorKind::InvalidTag,
        tag_offset,
        "invalid binary tag",
      ));
    }
    if tag == TAG_UNIT {
      (*self).position = tag_offset + 1usize;
      return visitor.visit_null();
    }
    if tag == TAG_BOOL {
      (*self).position = tag_offset + 1usize;
      let value = (*self).read_bool_payload()?;
      return visitor.visit_bool(value);
    }
    if tag == TAG_I64 {
      (*self).position = tag_offset + 1usize;
      let raw = (*self).read_le(8usize)?;
      return visitor.visit_i64(raw as i64);
    }
    if tag == TAG_U64 {
      (*self).position = tag_offset + 1usize;
      let raw = (*self).read_le(8usize)?;
      return visitor.visit_u64(raw as u64);
    }
    if tag == TAG_F64 {
      (*self).position = tag_offset + 1usize;
      let raw = (*self).read_le(8usize)?;
      let bits = raw as u64;
      return visitor.visit_f64(f64::from_bits(bits));
    }
    if tag == TAG_STRING {
      (*self).position = tag_offset + 1usize;
      let value = (*self).read_inline_string_value(
        "string exceeds max_string_bytes",
      )?;
      return visitor.visit_string(value);
    }
    if tag == TAG_SEQ {
      (*self).position = tag_offset + 1usize;
      let count = (*self).read_collection_count(1usize)?;
      (*self).push_frame(make_frame(
        FRAME_SEQ,
        Option::Some(count),
        STAGE_D_SEQ_ENTRY,
        VariantShape::Unit,
      ))?;
      visitor.visit_seq(self)?;
      return (*self).end_seq_value();
    }
    if tag == TAG_MAP {
      (*self).position = tag_offset + 1usize;
      let count = (*self).read_collection_count(2usize)?;
      (*self).push_frame(make_frame(
        FRAME_MAP,
        Option::Some(count),
        STAGE_D_MAP_ENTRY,
        VariantShape::Unit,
      ))?;
      visitor.visit_map(self)?;
      return (*self).end_map_value();
    }
    Result::Err((*self).make_error_at(
      ErrorKind::TypeMismatch,
      tag_offset,
      "binary value tag is not supported by the value model",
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
