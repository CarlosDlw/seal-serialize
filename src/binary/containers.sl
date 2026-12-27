//! Binary container framing for the encoder and decoder.
//!
//! Sequence, map, struct, and enum-variant frames share one state machine on
//! each side. Lengths are always canonical varints, struct fields and variant
//! names are UTF-8 strings, and skipped values are validated recursively with
//! the active limits.

module binary;

use de::FieldName;
use error::Error;
use error::ErrorKind;
use ser::VariantShape;
use std::option::Option;
use std::result::Result;
use std::str::from_utf8_checked;
use std::string::String;

impl Encoder {
  /// Updates the top frame's stage, count, and active path segment.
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

  /// Updates the top frame's start offset.
  func set_top_start(self: *mut Encoder, start: usize) {
    let frame = match (*self).frames.last_mut() {
      Option::Some(frame) => frame,
      Option::None => return,
    };
    (*frame).start = start;
  }

  /// Appends ten reserved bytes for an unknown-length count placeholder.
  func push_placeholder(self: *mut Encoder) -> Result<(), Error> {
    let mut index: usize = 0;
    while index < 10usize {
      (*self).push_byte(0u8)?;
      index += 1usize;
    }
    Result::Ok(())
  }

  /// Replaces a ten-byte placeholder with the canonical varint for `value`.
  func patch_varint(
    self: *mut Encoder,
    start: usize,
    value: u64,
  ) -> Result<(), Error> {
    let total = (*self).buffer.len();
    if start + 10usize > total {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "binary count placeholder is missing",
      ));
    }
    let mut bytes: [u8; 10] = [0u8; 10];
    let mut remaining = value;
    let mut length: usize = 0;
    while remaining >= 0x80u64 {
      bytes[length] = ((remaining & 0x7fu64) as u8) | 0x80u8;
      remaining = remaining >> 7u64;
      length += 1usize;
    }
    bytes[length] = remaining as u8;
    length += 1usize;

    let buffer = &mut (*self).buffer;
    let mut read = start + 10usize;
    let mut write = start + length;
    while read < total {
      let byte = (*buffer)[read];
      (*buffer)[write] = byte;
      write += 1usize;
      read += 1usize;
    }
    let mut copy_index: usize = 0;
    while copy_index < length {
      (*buffer)[start + copy_index] = bytes[copy_index];
      copy_index += 1usize;
    }
    (*buffer).truncate(total - (10usize - length));
    Result::Ok(())
  }

  /// Starts a sequence with a known or unknown element count.
  func begin_seq_encode(self: *mut Encoder, len: Option<usize>) -> Result<(), Error> {
    (*self).begin_value()?;
    match len {
      Option::Some(count) => {
        if count > (*self).limits.max_collection {
          return Result::Err((*self).make_error(
            ErrorKind::LengthLimit,
            "collection exceeds max_collection",
          ));
        }
        (*self).push_frame(make_frame(
          FRAME_SEQ,
          Option::Some(count),
          STAGE_E_SEQ_ENTRY,
          VariantShape::Unit,
        ))?;
        (*self).push_byte(TAG_SEQ)?;
        (*self).write_varint(count as u64)
      }
      Option::None => {
        (*self).push_frame(make_frame(
          FRAME_SEQ,
          Option::None,
          STAGE_E_SEQ_ENTRY,
          VariantShape::Unit,
        ))?;
        (*self).push_byte(TAG_SEQ)?;
        let start = (*self).buffer.len();
        (*self).set_top_start(start);
        (*self).push_placeholder()
      }
    }
  }

  /// Finishes the open sequence and validates its declared length.
  func end_seq_encode(self: *mut Encoder) -> Result<(), Error> {
    if (*self).frames.len() == 0usize {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "no sequence is open",
      ));
    }
    let info = (*self).read_top_frame();
    let (kind, stage, count, declared) = info;
    if kind != FRAME_SEQ {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "open frame is not a sequence",
      ));
    }
    if stage != STAGE_E_SEQ_ENTRY && stage != STAGE_E_SEQ_VALUE {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "sequence is in an invalid state",
      ));
    }
    match declared {
      Option::Some(len) => {
        if count != len {
          return Result::Err((*self).make_error(
            ErrorKind::InvalidState,
            "sequence element count does not match its declaration",
          ));
        }
      }
      Option::None => {
        let frames = (*self).frames.as_slice();
        let last = &(*frames)[frames.len() - 1usize];
        let start = (*last).start;
        (*self).patch_varint(start, count as u64)?;
      }
    }
    (*self).pop_frame()
  }

  /// Starts a map with a known or unknown entry count.
  func begin_map_encode(self: *mut Encoder, len: Option<usize>) -> Result<(), Error> {
    (*self).begin_value()?;
    match len {
      Option::Some(count) => {
        if count > (*self).limits.max_collection {
          return Result::Err((*self).make_error(
            ErrorKind::LengthLimit,
            "collection exceeds max_collection",
          ));
        }
        (*self).push_frame(make_frame(
          FRAME_MAP,
          Option::Some(count),
          STAGE_E_MAP_KEY,
          VariantShape::Unit,
        ))?;
        (*self).push_byte(TAG_MAP)?;
        (*self).write_varint(count as u64)
      }
      Option::None => {
        (*self).push_frame(make_frame(
          FRAME_MAP,
          Option::None,
          STAGE_E_MAP_KEY,
          VariantShape::Unit,
        ))?;
        (*self).push_byte(TAG_MAP)?;
        let start = (*self).buffer.len();
        (*self).set_top_start(start);
        (*self).push_placeholder()
      }
    }
  }

  /// Finishes the open map and validates its declared entry count.
  func end_map_encode(self: *mut Encoder) -> Result<(), Error> {
    if (*self).frames.len() == 0usize {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "no map is open",
      ));
    }
    let info = (*self).read_top_frame();
    let (kind, stage, count, declared) = info;
    if kind != FRAME_MAP || stage != STAGE_E_MAP_KEY {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "map entry is incomplete",
      ));
    }
    match declared {
      Option::Some(len) => {
        if count != len {
          return Result::Err((*self).make_error(
            ErrorKind::InvalidState,
            "map entry count does not match its declaration",
          ));
        }
      }
      Option::None => {
        let frames = (*self).frames.as_slice();
        let last = &(*frames)[frames.len() - 1usize];
        let start = (*last).start;
        (*self).patch_varint(start, count as u64)?;
      }
    }
    (*self).pop_frame()
  }

  /// Starts a named struct with a fixed field count.
  func begin_struct_encode(
    self: *mut Encoder,
    name: *str,
    len: usize,
  ) -> Result<(), Error> {
    let _ = name;
    (*self).begin_value()?;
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
    (*self).push_byte(TAG_STRUCT)?;
    (*self).write_varint(len as u64)
  }

  /// Writes one named struct field prefix and activates its path segment.
  func write_struct_field_encode(
    self: *mut Encoder,
    name: *str,
  ) -> Result<(), Error> {
    if (*self).frames.len() == 0usize {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "no struct is open",
      ));
    }
    let info = (*self).read_top_frame();
    let (kind, stage, count, declared_option) = info;
    if kind != FRAME_STRUCT
      || (stage != STAGE_E_STRUCT_FIELD && stage != STAGE_E_STRUCT_VALUE) {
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
          "failed to allocate struct field path",
        ));
      }
    };
    (*self).write_varint(name.len() as u64)?;
    (*self).push_bytes(name.as_bytes())?;
    (*self).write_top_frame(
      STAGE_E_STRUCT_VALUE,
      count + 1usize,
      Option::Some(PathSegment::Field(owned)),
    );
    Result::Ok(())
  }

  /// Finishes the open named struct.
  func end_struct_encode(self: *mut Encoder) -> Result<(), Error> {
    if (*self).frames.len() == 0usize {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "no struct is open",
      ));
    }
    let info = (*self).read_top_frame();
    let (kind, stage, count, declared) = info;
    if kind != FRAME_STRUCT
      || (stage != STAGE_E_STRUCT_FIELD && stage != STAGE_E_STRUCT_VALUE) {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "struct field value is incomplete",
      ));
    }
    match declared {
      Option::Some(len) => {
        if count != len {
          return Result::Err((*self).make_error(
            ErrorKind::InvalidState,
            "struct field count does not match its declaration",
          ));
        }
      }
      Option::None => {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "struct has no declared field count",
        ));
      }
    }
    (*self).pop_frame()
  }

  /// Starts an externally tagged enum variant.
  func begin_variant_encode(
    self: *mut Encoder,
    enum_name: *str,
    variant_name: *str,
    shape: VariantShape,
    len: usize,
  ) -> Result<(), Error> {
    let _ = enum_name;
    (*self).begin_value()?;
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
    if variant_name.len() > (*self).limits.max_string_bytes {
      return Result::Err((*self).make_error(
        ErrorKind::LengthLimit,
        "variant name exceeds max_string_bytes",
      ));
    }
    let owned = match String::from_str(variant_name) {
      Result::Ok(text) => text,
      Result::Err(_) => {
        return Result::Err((*self).make_error(
          ErrorKind::AllocationFailed,
          "failed to allocate variant path",
        ));
      }
    };
    let stage = match shape {
      VariantShape::Unit => STAGE_E_VARIANT_UNIT,
      VariantShape::Newtype => STAGE_E_VARIANT_NEWTYPE_EXPECT,
      VariantShape::Tuple => STAGE_E_VARIANT_PAYLOAD,
      VariantShape::Struct => STAGE_E_VARIANT_PAYLOAD,
    };
    let mut outer = make_frame(FRAME_VARIANT, Option::Some(len), stage, shape);
    outer.segment = Option::Some(PathSegment::Variant(owned));
    (*self).push_frame(outer)?;
    match shape {
      VariantShape::Tuple => {
        (*self).push_frame(make_frame(
          FRAME_SEQ,
          Option::Some(len),
          STAGE_E_SEQ_ENTRY,
          VariantShape::Unit,
        ))?;
      }
      VariantShape::Struct => {
        (*self).push_frame(make_frame(
          FRAME_STRUCT,
          Option::Some(len),
          STAGE_E_STRUCT_FIELD,
          VariantShape::Unit,
        ))?;
      }
      VariantShape::Unit => {}
      VariantShape::Newtype => {}
    }
    (*self).push_byte(TAG_VARIANT)?;
    (*self).write_varint(variant_name.len() as u64)?;
    (*self).push_bytes(variant_name.as_bytes())?;
    match shape {
      VariantShape::Unit => (*self).push_byte(TAG_UNIT),
      VariantShape::Newtype => Result::Ok(()),
      VariantShape::Tuple => {
        (*self).push_byte(TAG_SEQ)?;
        (*self).write_varint(len as u64)
      }
      VariantShape::Struct => {
        (*self).push_byte(TAG_STRUCT)?;
        (*self).write_varint(len as u64)
      }
    }
  }

  /// Finishes the open enum variant.
  func end_variant_encode(self: *mut Encoder) -> Result<(), Error> {
    if (*self).frames.len() == 0usize {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "no variant is open",
      ));
    }
    // Tuple and struct payloads are closed by the variant trailer itself.
    let frames = (*self).frames.as_slice();
    let top = &(*frames)[frames.len() - 1usize];
    let payload_kind = (*top).kind;
    if payload_kind == FRAME_SEQ || payload_kind == FRAME_STRUCT {
      if (*self).frames.len() < 2usize {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "variant payload has no enclosing variant",
        ));
      }
      let parent = &(*frames)[frames.len() - 2usize];
      if (*parent).kind != FRAME_VARIANT {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "variant payload has no enclosing variant",
        ));
      }
      if payload_kind == FRAME_SEQ {
        (*self).end_seq_encode()?;
      } else {
        (*self).end_struct_encode()?;
      }
    }
    let frames = (*self).frames.as_slice();
    let top = &(*frames)[frames.len() - 1usize];
    if (*top).kind != FRAME_VARIANT {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "open frame is not a variant",
      ));
    }
    let shape = (*top).shape;
    let stage = (*top).stage;
    match shape {
      VariantShape::Unit => {
        if stage != STAGE_E_VARIANT_UNIT {
          return Result::Err((*self).make_error(
            ErrorKind::InvalidState,
            "unit variant is incomplete",
          ));
        }
      }
      VariantShape::Newtype => {
        if stage != STAGE_E_VARIANT_AFTER {
          return Result::Err((*self).make_error(
            ErrorKind::InvalidState,
            "newtype variant payload is incomplete",
          ));
        }
      }
      VariantShape::Tuple => {
        if stage != STAGE_E_VARIANT_PAYLOAD {
          return Result::Err((*self).make_error(
            ErrorKind::InvalidState,
            "tuple variant payload is incomplete",
          ));
        }
      }
      VariantShape::Struct => {
        if stage != STAGE_E_VARIANT_PAYLOAD {
          return Result::Err((*self).make_error(
            ErrorKind::InvalidState,
            "struct variant payload is incomplete",
          ));
        }
      }
    }
    (*self).pop_frame()
  }
}

impl<'a> Decoder<'a> {
  /// Updates the top frame's stage, count, and active path segment.
  func write_top_frame(
    self: *mut Decoder<'a>,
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

  /// Updates the top frame's active path segment.
  func write_top_segment(
    self: *mut Decoder<'a>,
    segment: Option<PathSegment>,
  ) {
    let frame = match (*self).frames.last_mut() {
      Option::Some(frame) => frame,
      Option::None => return,
    };
    (*frame).segment = segment;
  }

  /// Updates the top variant frame's shape and stage.
  func write_top_variant(
    self: *mut Decoder<'a>,
    shape: VariantShape,
    stage: u8,
  ) {
    let frame = match (*self).frames.last_mut() {
      Option::Some(frame) => frame,
      Option::None => return,
    };
    (*frame).shape = shape;
    (*frame).stage = stage;
  }

  /// Reads a length-prefixed inline UTF-8 string and copies it.
  func read_inline_string_value(
    self: *mut Decoder<'a>,
    limit_message: *str,
  ) -> Result<String, Error> {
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
        limit_message,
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

  /// Validates and skips a length-prefixed inline UTF-8 string.
  func skip_inline_string_value(
    self: *mut Decoder<'a>,
    limit_message: *str,
  ) -> Result<(), Error> {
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
        limit_message,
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
    match from_utf8_checked(bytes) {
      Result::Ok(_) => {
        (*self).position = payload_end;
        Result::Ok(())
      }
      Result::Err(error) => Result::Err((*self).make_error_at(
        ErrorKind::InvalidUtf8,
        payload_start + error.valid_up_to(),
        "string is not valid UTF-8",
      )),
    }
  }

  /// Reads a collection count varint, checks limits, and bounds remaining
  /// input with the minimum bytes each entry needs.
  func read_collection_count(self: *mut Decoder<'a>, minimum_bytes: usize) -> Result<usize, Error> {
    let length_offset = (*self).position;
    let raw_count = (*self).read_varint()?;
    let count = raw_count as usize;
    if (count as u64) != raw_count {
      return Result::Err((*self).make_error_at(
        ErrorKind::LengthLimit,
        length_offset,
        "collection count exceeds target capacity",
      ));
    }
    if count > (*self).limits.max_collection {
      return Result::Err((*self).make_error_at(
        ErrorKind::LengthLimit,
        length_offset,
        "collection exceeds max_collection",
      ));
    }
    let remaining = (*self).input.len() - (*self).position;
    if minimum_bytes > 0usize && count > remaining / minimum_bytes {
      return Result::Err((*self).make_error_at(
        ErrorKind::LengthLimit,
        length_offset,
        "collection count exceeds remaining input",
      ));
    }
    Result::Ok(count)
  }

  /// Finishes an open option payload if its stage is complete.
  func finish_option_value(self: *mut Decoder<'a>) -> Result<(), Error> {
    if (*self).frames.len() == 0usize {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "no option payload is open",
      ));
    }
    let info = (*self).read_top_frame();
    let (kind, stage, count, declared) = info;
    let _ = count;
    let _ = declared;
    if kind != FRAME_OPTION || stage != STAGE_D_OPTION_AFTER {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "option payload is incomplete",
      ));
    }
    (*self).pop_frame()
  }

  /// Starts a sequence after the parent value was prepared.
  func begin_seq_value(self: *mut Decoder<'a>) -> Result<(), Error> {
    (*self).prepare_value()?;
    (*self).read_expected_tag(TAG_SEQ, "expected sequence")?;
    let count = (*self).read_collection_count(1usize)?;
    (*self).push_frame(make_frame(
      FRAME_SEQ,
      Option::Some(count),
      STAGE_D_SEQ_ENTRY,
      VariantShape::Unit,
    ))
  }

  /// Advances to the next sequence element or marks the sequence closed.
  func advance_seq_value(self: *mut Decoder<'a>) -> Result<bool, Error> {
    if (*self).frames.len() == 0usize {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "no sequence is open",
      ));
    }
    let info = (*self).read_top_frame();
    let (kind, stage, count, declared_option) = info;
    if kind != FRAME_SEQ {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "open frame is not a sequence",
      ));
    }
    if stage != STAGE_D_SEQ_ENTRY && stage != STAGE_D_SEQ_AFTER {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "sequence is in an invalid state",
      ));
    }
    if stage == STAGE_D_SEQ_AFTER {
      (*self).write_top_segment(Option::None);
    }
    let declared = match declared_option {
      Option::Some(value) => value,
      Option::None => 0usize,
    };
    if count >= declared {
      (*self).write_top_frame(STAGE_D_SEQ_CLOSED_PENDING, count, Option::None);
      return Result::Ok(false);
    }
    (*self).write_top_frame(
      STAGE_D_SEQ_VALUE_PENDING,
      count + 1usize,
      Option::Some(PathSegment::Index(count)),
    );
    Result::Ok(true)
  }

  /// Closes the open sequence.
  func end_seq_value(self: *mut Decoder<'a>) -> Result<(), Error> {
    if (*self).frames.len() == 0usize {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "no sequence is open",
      ));
    }
    let info = (*self).read_top_frame();
    let (kind, stage, count, declared_option) = info;
    if kind != FRAME_SEQ {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "open frame is not a sequence",
      ));
    }
    if stage != STAGE_D_SEQ_CLOSED_PENDING {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "sequence is not ready to close",
      ));
    }
    match declared_option {
      Option::Some(declared) => {
        if count != declared {
          return Result::Err((*self).make_error(
            ErrorKind::InvalidState,
            "sequence length does not match its declaration",
          ));
        }
      }
      Option::None => {}
    }
    (*self).pop_frame()
  }

  /// Starts a map after the parent value was prepared.
  func begin_map_value(self: *mut Decoder<'a>) -> Result<(), Error> {
    (*self).prepare_value()?;
    (*self).read_expected_tag(TAG_MAP, "expected map")?;
    let count = (*self).read_collection_count(2usize)?;
    (*self).push_frame(make_frame(
      FRAME_MAP,
      Option::Some(count),
      STAGE_D_MAP_ENTRY,
      VariantShape::Unit,
    ))
  }

  /// Advances to the next map entry or marks the map closed.
  func advance_map_value(self: *mut Decoder<'a>) -> Result<bool, Error> {
    if (*self).frames.len() == 0usize {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "no map is open",
      ));
    }
    let info = (*self).read_top_frame();
    let (kind, stage, count, declared_option) = info;
    if kind != FRAME_MAP {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "open frame is not a map",
      ));
    }
    if stage != STAGE_D_MAP_ENTRY && stage != STAGE_D_MAP_AFTER {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "map is in an invalid state",
      ));
    }
    if stage == STAGE_D_MAP_AFTER {
      (*self).write_top_segment(Option::None);
    }
    let declared = match declared_option {
      Option::Some(value) => value,
      Option::None => 0usize,
    };
    if count >= declared {
      (*self).write_top_frame(STAGE_D_MAP_CLOSED_PENDING, count, Option::None);
      return Result::Ok(false);
    }
    (*self).write_top_frame(
      STAGE_D_MAP_KEY_PENDING,
      count + 1usize,
      Option::Some(PathSegment::MapKey(count)),
    );
    Result::Ok(true)
  }

  /// Closes the open map.
  func end_map_value(self: *mut Decoder<'a>) -> Result<(), Error> {
    if (*self).frames.len() == 0usize {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "no map is open",
      ));
    }
    let info = (*self).read_top_frame();
    let (kind, stage, count, declared_option) = info;
    if kind != FRAME_MAP {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "open frame is not a map",
      ));
    }
    if stage != STAGE_D_MAP_CLOSED_PENDING {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "map is not ready to close",
      ));
    }
    match declared_option {
      Option::Some(declared) => {
        if count != declared {
          return Result::Err((*self).make_error(
            ErrorKind::InvalidState,
            "map length does not match its declaration",
          ));
        }
      }
      Option::None => {}
    }
    (*self).pop_frame()
  }

  /// Starts a named struct after the parent value was prepared.
  func begin_struct_value(
    self: *mut Decoder<'a>,
    name: *str,
    len: usize,
  ) -> Result<(), Error> {
    let _ = name;
    let _ = len;
    (*self).prepare_value()?;
    (*self).read_expected_tag(TAG_STRUCT, "expected struct")?;
    let count = (*self).read_collection_count(2usize)?;
    (*self).push_frame(make_frame(
      FRAME_STRUCT,
      Option::Some(count),
      STAGE_D_STRUCT_FIELD,
      VariantShape::Unit,
    ))
  }

  /// Advances to the next struct field or marks the struct closed.
  func advance_struct_value(self: *mut Decoder<'a>) -> Result<bool, Error> {
    if (*self).frames.len() == 0usize {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "no struct is open",
      ));
    }
    let info = (*self).read_top_frame();
    let (kind, stage, count, declared_option) = info;
    if kind != FRAME_STRUCT {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "open frame is not a struct",
      ));
    }
    if stage != STAGE_D_STRUCT_FIELD && stage != STAGE_D_STRUCT_AFTER {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "struct is in an invalid state",
      ));
    }
    if stage == STAGE_D_STRUCT_AFTER {
      (*self).write_top_segment(Option::None);
    }
    let declared = match declared_option {
      Option::Some(value) => value,
      Option::None => 0usize,
    };
    if count >= declared {
      (*self).write_top_frame(STAGE_D_STRUCT_CLOSED_PENDING, count, Option::None);
      return Result::Ok(false);
    }
    (*self).write_top_frame(STAGE_D_STRUCT_NAME_PENDING, count, Option::None);
    Result::Ok(true)
  }

  /// Reads the next struct field name and activates its path segment.
  func read_struct_field_name_value(
    self: *mut Decoder<'a>,
  ) -> Result<FieldName, Error> {
    if (*self).frames.len() == 0usize {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "no struct is open",
      ));
    }
    let info = (*self).read_top_frame();
    let (kind, stage, count, declared) = info;
    let _ = declared;
    if kind != FRAME_STRUCT || stage != STAGE_D_STRUCT_NAME_PENDING {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "struct field name is not expected here",
      ));
    }
    let name_offset = (*self).position;
    let text = (*self).read_inline_string_value(
      "struct field name exceeds max_string_bytes",
    )?;
    let path_copy = match String::from_str(text.as_str()) {
      Result::Ok(copy) => copy,
      Result::Err(_) => {
        return Result::Err((*self).make_error_at(
          ErrorKind::AllocationFailed,
          name_offset,
          "failed to allocate struct field path",
        ));
      }
    };
    (*self).write_top_frame(
      STAGE_D_STRUCT_VALUE_PENDING,
      count + 1usize,
      Option::Some(PathSegment::Field(path_copy)),
    );
    Result::Ok(FieldName::from_owned(text))
  }

  /// Closes the open named struct.
  func end_struct_value(self: *mut Decoder<'a>) -> Result<(), Error> {
    if (*self).frames.len() == 0usize {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "no struct is open",
      ));
    }
    let info = (*self).read_top_frame();
    let (kind, stage, count, declared_option) = info;
    if kind != FRAME_STRUCT {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "open frame is not a struct",
      ));
    }
    if stage != STAGE_D_STRUCT_CLOSED_PENDING {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "struct is not ready to close",
      ));
    }
    match declared_option {
      Option::Some(declared) => {
        if count != declared {
          return Result::Err((*self).make_error(
            ErrorKind::InvalidState,
            "struct field count does not match its declaration",
          ));
        }
      }
      Option::None => {}
    }
    (*self).pop_frame()
  }

  /// Reads a variant tag and returns its decoded name.
  func begin_variant_value(
    self: *mut Decoder<'a>,
    enum_name: *str,
  ) -> Result<String, Error> {
    let _ = enum_name;
    (*self).prepare_value()?;
    (*self).check_depth()?;
    (*self).read_expected_tag(TAG_VARIANT, "expected enum variant")?;
    let name_offset = (*self).position;
    let name = (*self).read_inline_string_value(
      "variant name exceeds max_string_bytes",
    )?;
    let path_copy = match String::from_str(name.as_str()) {
      Result::Ok(copy) => copy,
      Result::Err(_) => {
        return Result::Err((*self).make_error_at(
          ErrorKind::AllocationFailed,
          name_offset,
          "failed to allocate variant path",
        ));
      }
    };
    let mut frame = make_frame(
      FRAME_VARIANT,
      Option::None,
      STAGE_D_VARIANT_NAME_READ,
      VariantShape::Unit,
    );
    frame.segment = Option::Some(PathSegment::Variant(path_copy));
    frame.start = name_offset;
    (*self).push_frame(frame)?;
    Result::Ok(name)
  }

  /// Validates and starts the payload framing for the matched variant shape.
  func start_variant_shape_value(
    self: *mut Decoder<'a>,
    shape: VariantShape,
    len: usize,
  ) -> Result<(), Error> {
    if (*self).frames.len() == 0usize {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "no variant is open",
      ));
    }
    let info = (*self).read_top_frame();
    let (kind, stage, count, declared) = info;
    let _ = count;
    let _ = declared;
    if kind != FRAME_VARIANT {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "open frame is not a variant",
      ));
    }
    if stage != STAGE_D_VARIANT_NAME_READ {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "variant payload was already started",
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
        (*self).read_expected_tag(TAG_UNIT, "expected unit payload for unit variant")?;
        (*self).write_top_variant(VariantShape::Unit, STAGE_D_VARIANT_UNIT_DONE);
      }
      VariantShape::Newtype => {
        if len != 1usize {
          return Result::Err((*self).make_error(
            ErrorKind::InvalidState,
            "newtype variant length must be one",
          ));
        }
        (*self).write_top_variant(
          VariantShape::Newtype,
          STAGE_D_VARIANT_NEWTYPE_EXPECT,
        );
      }
      VariantShape::Tuple => {
        (*self).read_expected_tag(TAG_SEQ, "expected sequence for tuple variant")?;
        let count_value = (*self).read_collection_count(1usize)?;
        (*self).write_top_variant(
          VariantShape::Tuple,
          STAGE_D_VARIANT_PAYLOAD_STARTED,
        );
        (*self).push_frame(make_frame(
          FRAME_SEQ,
          Option::Some(count_value),
          STAGE_D_SEQ_ENTRY,
          VariantShape::Unit,
        ))?;
      }
      VariantShape::Struct => {
        (*self).read_expected_tag(TAG_STRUCT, "expected struct for struct variant")?;
        let count_value = (*self).read_collection_count(2usize)?;
        (*self).write_top_variant(
          VariantShape::Struct,
          STAGE_D_VARIANT_PAYLOAD_STARTED,
        );
        (*self).push_frame(make_frame(
          FRAME_STRUCT,
          Option::Some(count_value),
          STAGE_D_STRUCT_FIELD,
          VariantShape::Unit,
        ))?;
      }
    }
    Result::Ok(())
  }

  /// Closes the open variant frame.
  func end_variant_value(self: *mut Decoder<'a>) -> Result<(), Error> {
    if (*self).frames.len() == 0usize {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "no variant is open",
      ));
    }
    let frames = (*self).frames.as_slice();
    let top = &(*frames)[frames.len() - 1usize];
    if (*top).kind != FRAME_VARIANT {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "open frame is not a variant",
      ));
    }
    let shape = (*top).shape;
    let stage = (*top).stage;
    match shape {
      VariantShape::Unit => {
        if stage != STAGE_D_VARIANT_UNIT_DONE {
          return Result::Err((*self).make_error(
            ErrorKind::InvalidState,
            "unit variant is not ready to close",
          ));
        }
      }
      VariantShape::Newtype => {
        if stage != STAGE_D_VARIANT_AFTER {
          return Result::Err((*self).make_error(
            ErrorKind::InvalidState,
            "newtype variant payload is incomplete",
          ));
        }
      }
      VariantShape::Tuple => {
        if stage != STAGE_D_VARIANT_PAYLOAD_STARTED {
          return Result::Err((*self).make_error(
            ErrorKind::InvalidState,
            "tuple variant payload is incomplete",
          ));
        }
      }
      VariantShape::Struct => {
        if stage != STAGE_D_VARIANT_PAYLOAD_STARTED {
          return Result::Err((*self).make_error(
            ErrorKind::InvalidState,
            "struct variant payload is incomplete",
          ));
        }
      }
    }
    (*self).pop_frame()
  }

  /// Skips and validates one complete binary value with active limits.
  func skip_one_value(self: *mut Decoder<'a>) -> Result<(), Error> {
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
    (*self).position = tag_offset + 1usize;
    if tag == TAG_UNIT {
      return Result::Ok(());
    }
    if tag == TAG_BOOL {
      let payload_offset = (*self).position;
      let byte = (*self).read_byte()?;
      if byte == 0u8 || byte == 1u8 {
        return Result::Ok(());
      }
      return Result::Err((*self).make_error_at(
        ErrorKind::InvalidBool,
        payload_offset,
        "invalid bool payload",
      ));
    }
    if tag == TAG_OPTION_NONE {
      (*self).check_depth()?;
      return Result::Ok(());
    }
    if tag == TAG_OPTION_SOME {
      (*self).push_frame(make_frame(
        FRAME_OPTION,
        Option::None,
        STAGE_D_OPTION_EXPECT,
        VariantShape::Unit,
      ))?;
      (*self).skip_one_value()?;
      return (*self).finish_option_value();
    }
    if tag == TAG_I8 || tag == TAG_U8 {
      let _ = (*self).read_le(1usize)?;
      return Result::Ok(());
    }
    if tag == TAG_I16 || tag == TAG_U16 {
      let _ = (*self).read_le(2usize)?;
      return Result::Ok(());
    }
    if tag == TAG_I32 || tag == TAG_U32 || tag == TAG_F32 {
      let _ = (*self).read_le(4usize)?;
      return Result::Ok(());
    }
    if tag == TAG_I64 || tag == TAG_U64 || tag == TAG_ISIZE || tag == TAG_USIZE || tag == TAG_F64 {
      let _ = (*self).read_le(8usize)?;
      return Result::Ok(());
    }
    if tag == TAG_I128 || tag == TAG_U128 {
      let _ = (*self).read_le(16usize)?;
      return Result::Ok(());
    }
    if tag == TAG_CHAR {
      let payload_offset = (*self).position;
      let raw = (*self).read_le(4usize)?;
      match char::try_from(raw as u32) {
        Result::Ok(_) => return Result::Ok(()),
        Result::Err(_) => {
          return Result::Err((*self).make_error_at(
            ErrorKind::InvalidChar,
            payload_offset,
            "char payload is not a Unicode scalar value",
          ));
        }
      }
    }
    if tag == TAG_STRING {
      return (*self).skip_inline_string_value("string exceeds max_string_bytes");
    }
    if tag == TAG_SEQ {
      let count = (*self).read_collection_count(1usize)?;
      (*self).push_frame(make_frame(
        FRAME_SEQ,
        Option::Some(count),
        STAGE_D_SEQ_ENTRY,
        VariantShape::Unit,
      ))?;
      while (*self).advance_seq_value()? {
        (*self).skip_one_value()?;
      }
      return (*self).end_seq_value();
    }
    if tag == TAG_MAP {
      let count = (*self).read_collection_count(2usize)?;
      (*self).push_frame(make_frame(
        FRAME_MAP,
        Option::Some(count),
        STAGE_D_MAP_ENTRY,
        VariantShape::Unit,
      ))?;
      while (*self).advance_map_value()? {
        (*self).skip_one_value()?;
        (*self).skip_one_value()?;
      }
      return (*self).end_map_value();
    }
    if tag == TAG_STRUCT {
      let count = (*self).read_collection_count(2usize)?;
      (*self).push_frame(make_frame(
        FRAME_STRUCT,
        Option::Some(count),
        STAGE_D_STRUCT_FIELD,
        VariantShape::Unit,
      ))?;
      while (*self).advance_struct_value()? {
        let _ = (*self).read_struct_field_name_value()?;
        (*self).skip_one_value()?;
      }
      return (*self).end_struct_value();
    }
    if tag == TAG_VARIANT {
      (*self).check_depth()?;
      let name_offset = (*self).position;
      let name = (*self).read_inline_string_value(
        "variant name exceeds max_string_bytes",
      )?;
      let mut frame = make_frame(
        FRAME_VARIANT,
        Option::None,
        STAGE_D_VARIANT_NEWTYPE_EXPECT,
        VariantShape::Unit,
      );
      frame.segment = Option::Some(PathSegment::Variant(name));
      frame.start = name_offset;
      (*self).push_frame(frame)?;
      (*self).skip_one_value()?;
      let info = (*self).read_top_frame();
      let (kind, stage, count, declared) = info;
      let _ = count;
      let _ = declared;
      if kind != FRAME_VARIANT || stage != STAGE_D_VARIANT_AFTER {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "variant payload is incomplete",
        ));
      }
      return (*self).pop_frame();
    }
    Result::Err((*self).make_error_at(
      ErrorKind::InvalidTag,
      tag_offset,
      "invalid binary tag",
    ))
  }
}
