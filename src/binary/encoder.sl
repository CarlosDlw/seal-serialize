//! Canonical binary encoder.
//!
//! The encoder writes the `SLSB` header, one-byte value tags, fixed-width
//! little-endian scalar payloads, and canonical unsigned LEB128 lengths. Every
//! output growth uses fallible allocation and maps failure to
//! `ErrorKind::AllocationFailed`.

module binary;

use error::Error;
use error::ErrorKind;
use limits::Limits;
use ser::Serialize;
use ser::Serializer;
use ser::VariantShape;
use std::option::Option;
use std::result::Result;
use std::vec::Vec;

/// Owns a binary output buffer and one-value encoding state.
///
/// Create with `new` or `with_limits`, call `encode` once, then consume the
/// encoder with `into_bytes`. Reusing an encoder after a value or after a
/// failure returns `InvalidState`.
public struct Encoder {
  buffer: Vec<u8>,
  limits: Limits,
  frames: Vec<Frame>,
  header_written: bool,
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
      buffer: Vec::<u8>::new(),
      limits: limits,
      frames: Vec::<Frame>::new(),
      header_written: false,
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
    (*self).write_header()?;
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

  /// Consumes the encoder and returns the encoded bytes.
  ///
  /// Returns `ErrorKind::InvalidState` when no value was encoded or the last
  /// encoding attempt failed.
  public func into_bytes(self: Encoder) -> Result<Vec<u8>, Error> {
    if self.failed || !self.wrote {
      return Result::Err(Error::with_message(
        ErrorKind::InvalidState,
        "encoder has no completed binary value",
      ));
    }
    Result::Ok(self.buffer)
  }

  /// Writes the fixed magic and format version once.
  func write_header(self: *mut Encoder) -> Result<(), Error> {
    if (*self).header_written {
      return Result::Ok(());
    }
    let magic = MAGIC;
    (*self).push_bytes(&magic[0..4])?;
    (*self).push_byte(FORMAT_VERSION)?;
    (*self).header_written = true;
    Result::Ok(())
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

  /// Validates that one value is expected and updates the parent frame.
  func begin_value(self: *mut Encoder) -> Result<(), Error> {
    if (*self).frames.len() == 0usize {
      if (*self).started {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "encoder already wrote a root value",
        ));
      }
      (*self).started = true;
      return Result::Ok(());
    }
    let info = (*self).read_top_frame();
    let (kind, stage, count, declared) = info;
    let _ = count;
    let _ = declared;
    if kind == FRAME_OPTION {
      if stage != STAGE_E_OPTION_EXPECT {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "option payload is not expected here",
        ));
      }
      (*self).write_top_stage(STAGE_E_OPTION_AFTER);
      return Result::Ok(());
    }
    if kind == FRAME_SEQ {
      if stage != STAGE_E_SEQ_ENTRY && stage != STAGE_E_SEQ_VALUE {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "sequence element is not expected here",
        ));
      }
      match declared {
        Option::Some(value) => {
          if count >= value {
            return Result::Err((*self).make_error(
              ErrorKind::InvalidState,
              "sequence element count exceeds its declaration",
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
      (*self).write_top_frame(
        STAGE_E_SEQ_VALUE,
        count + 1usize,
        Option::Some(PathSegment::Index(count)),
      );
      return Result::Ok(());
    }
    if kind == FRAME_MAP {
      if stage == STAGE_E_MAP_KEY {
        match declared {
          Option::Some(value) => {
            if count >= value {
              return Result::Err((*self).make_error(
                ErrorKind::InvalidState,
                "map entry count exceeds its declaration",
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
        (*self).write_top_frame(
          STAGE_E_MAP_VALUE,
          count + 1usize,
          Option::Some(PathSegment::MapKey(count)),
        );
        return Result::Ok(());
      }
      if stage == STAGE_E_MAP_VALUE {
        let index = match count > 0usize {
          true => count - 1usize,
          false => 0usize,
        };
        (*self).write_top_frame(
          STAGE_E_MAP_KEY,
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
      if stage != STAGE_E_STRUCT_VALUE {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "struct field value is not expected here",
        ));
      }
      return Result::Ok(());
    }
    if kind == FRAME_VARIANT {
      if stage != STAGE_E_VARIANT_NEWTYPE_EXPECT {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "variant payload is not expected here",
        ));
      }
      (*self).write_top_stage(STAGE_E_VARIANT_AFTER);
      return Result::Ok(());
    }
    Result::Err((*self).make_error(
      ErrorKind::InvalidState,
      "encoder frame is in an invalid state",
    ))
  }

  /// Appends raw bytes fallibly.
  func push_bytes(self: *mut Encoder, bytes: *[u8]) -> Result<(), Error> {
    match (*self).buffer.try_reserve(bytes.len()) {
      Result::Ok(()) => {
        (*self).buffer.extend_from_slice(bytes);
        Result::Ok(())
      }
      Result::Err(_) => Result::Err((*self).make_error(
        ErrorKind::AllocationFailed,
        "failed to allocate binary output",
      )),
    }
  }

  /// Appends one byte fallibly.
  func push_byte(self: *mut Encoder, value: u8) -> Result<(), Error> {
    match (*self).buffer.try_push(value) {
      Result::Ok(()) => Result::Ok(()),
      Result::Err(_) => Result::Err((*self).make_error(
        ErrorKind::AllocationFailed,
        "failed to allocate binary output",
      )),
    }
  }

  /// Writes one canonical unsigned LEB128 integer.
  func write_varint(self: *mut Encoder, value: u64) -> Result<(), Error> {
    let mut remaining = value;
    while remaining >= 0x80u64 {
      (*self).push_byte(((remaining & 0x7fu64) as u8) | 0x80u8)?;
      remaining = remaining >> 7u64;
    }
    (*self).push_byte(remaining as u8)
  }

  /// Writes the low `width` bytes of `value` in little-endian order.
  func write_le(self: *mut Encoder, value: u128, width: usize) -> Result<(), Error> {
    let mut remaining = value;
    let mut index: usize = 0;
    while index < width {
      (*self).push_byte((remaining & 0xffu128) as u8)?;
      remaining = remaining >> 8u128;
      index += 1usize;
    }
    Result::Ok(())
  }

  /// Writes one tagged little-endian scalar payload.
  func write_tagged_le(
    self: *mut Encoder,
    tag: u8,
    width: usize,
    value: u128,
  ) -> Result<(), Error> {
    (*self).begin_value()?;
    (*self).push_byte(tag)?;
    (*self).write_le(value, width)
  }

}

impl Serializer for Encoder {
  func serialize_bool(self: *mut Encoder, value: bool) -> Result<(), Error> {
    (*self).begin_value()?;
    (*self).push_byte(TAG_BOOL)?;
    if value {
      (*self).push_byte(1u8)
    } else {
      (*self).push_byte(0u8)
    }
  }

  func serialize_i8(self: *mut Encoder, value: i8) -> Result<(), Error> {
    (*self).write_tagged_le(TAG_I8, 1usize, value as u128)
  }

  func serialize_i16(self: *mut Encoder, value: i16) -> Result<(), Error> {
    (*self).write_tagged_le(TAG_I16, 2usize, value as u128)
  }

  func serialize_i32(self: *mut Encoder, value: i32) -> Result<(), Error> {
    (*self).write_tagged_le(TAG_I32, 4usize, value as u128)
  }

  func serialize_i64(self: *mut Encoder, value: i64) -> Result<(), Error> {
    (*self).write_tagged_le(TAG_I64, 8usize, value as u128)
  }

  func serialize_i128(self: *mut Encoder, value: i128) -> Result<(), Error> {
    (*self).write_tagged_le(TAG_I128, 16usize, value as u128)
  }

  func serialize_isize(self: *mut Encoder, value: isize) -> Result<(), Error> {
    (*self).write_tagged_le(TAG_ISIZE, 8usize, (value as i128) as u128)
  }

  func serialize_u8(self: *mut Encoder, value: u8) -> Result<(), Error> {
    (*self).write_tagged_le(TAG_U8, 1usize, value as u128)
  }

  func serialize_u16(self: *mut Encoder, value: u16) -> Result<(), Error> {
    (*self).write_tagged_le(TAG_U16, 2usize, value as u128)
  }

  func serialize_u32(self: *mut Encoder, value: u32) -> Result<(), Error> {
    (*self).write_tagged_le(TAG_U32, 4usize, value as u128)
  }

  func serialize_u64(self: *mut Encoder, value: u64) -> Result<(), Error> {
    (*self).write_tagged_le(TAG_U64, 8usize, value as u128)
  }

  func serialize_u128(self: *mut Encoder, value: u128) -> Result<(), Error> {
    (*self).write_tagged_le(TAG_U128, 16usize, value)
  }

  func serialize_usize(self: *mut Encoder, value: usize) -> Result<(), Error> {
    (*self).write_tagged_le(TAG_USIZE, 8usize, (value as u64) as u128)
  }

  func serialize_f32(self: *mut Encoder, value: f32) -> Result<(), Error> {
    (*self).write_tagged_le(TAG_F32, 4usize, value.to_bits() as u128)
  }

  func serialize_f64(self: *mut Encoder, value: f64) -> Result<(), Error> {
    (*self).write_tagged_le(TAG_F64, 8usize, value.to_bits() as u128)
  }

  func serialize_char(self: *mut Encoder, value: char) -> Result<(), Error> {
    (*self).write_tagged_le(TAG_CHAR, 4usize, value.to_u32() as u128)
  }

  func serialize_str(self: *mut Encoder, value: *str) -> Result<(), Error> {
    (*self).begin_value()?;
    let length = value.len();
    if length > (*self).limits.max_string_bytes {
      return Result::Err((*self).make_error(
        ErrorKind::LengthLimit,
        "string exceeds max_string_bytes",
      ));
    }
    (*self).push_byte(TAG_STRING)?;
    (*self).write_varint(length as u64)?;
    (*self).push_bytes(value.as_bytes())
  }

  func serialize_unit(self: *mut Encoder) -> Result<(), Error> {
    (*self).begin_value()?;
    (*self).push_byte(TAG_UNIT)
  }

  func serialize_none(self: *mut Encoder) -> Result<(), Error> {
    (*self).begin_value()?;
    (*self).check_depth()?;
    (*self).push_byte(TAG_OPTION_NONE)
  }

  func serialize_some(self: *mut Encoder) -> Result<(), Error> {
    (*self).begin_value()?;
    (*self).push_frame(make_frame(
      FRAME_OPTION,
      Option::None,
      STAGE_E_OPTION_EXPECT,
      VariantShape::Unit,
    ))?;
    (*self).push_byte(TAG_OPTION_SOME)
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
    (*self).begin_seq_encode(len)
  }

  func serialize_seq_end(self: *mut Encoder) -> Result<(), Error> {
    (*self).end_seq_encode()
  }

  func serialize_map(self: *mut Encoder, len: Option<usize>) -> Result<(), Error> {
    (*self).begin_map_encode(len)
  }

  func serialize_map_end(self: *mut Encoder) -> Result<(), Error> {
    (*self).end_map_encode()
  }

  func serialize_struct(self: *mut Encoder, name: *str, len: usize) -> Result<(), Error> {
    (*self).begin_struct_encode(name, len)
  }

  func serialize_struct_field(self: *mut Encoder, name: *str) -> Result<(), Error> {
    (*self).write_struct_field_encode(name)
  }

  func serialize_struct_end(self: *mut Encoder) -> Result<(), Error> {
    (*self).end_struct_encode()
  }

  func serialize_variant(
    self: *mut Encoder,
    enum_name: *str,
    variant_name: *str,
    shape: VariantShape,
    len: usize,
  ) -> Result<(), Error> {
    (*self).begin_variant_encode(enum_name, variant_name, shape, len)
  }

  func serialize_variant_end(self: *mut Encoder) -> Result<(), Error> {
    (*self).end_variant_encode()
  }

  func error(self: *Encoder, kind: ErrorKind, message: *str) -> Error {
    (*self).make_error(kind, message)
  }
}
