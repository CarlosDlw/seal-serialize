//! JSON container and wrapper framing for the decoder.
//!
//! This fragment implements the state machine behind sequence, map, struct,
//! enum-variant, option, and skip operations. Each open container has a frame
//! with an explicit stage, element count, and active path segment, so malformed
//! separators, trailing commas, and incomplete payloads are diagnosed at the
//! exact byte offset instead of leaking into caller code.

module json;

use de::FieldName;
use error::Error;
use error::ErrorKind;
use ser::VariantShape;
use std::option::Option;
use std::result::Result;
use std::string::String;

impl<'a> Decoder<'a> {
  /// Copies the top frame's scalar fields without keeping a borrow.
  func read_top_frame(
    self: *Decoder<'a>,
  ) -> (u8, u8, usize, Option<usize>, VariantShape, usize) {
    let frames = (*self).frames.as_slice();
    let frame = &(*frames)[frames.len() - 1usize];
    (
      (*frame).kind,
      (*frame).stage,
      (*frame).count,
      (*frame).declared,
      (*frame).shape,
      (*frame).start,
    )
  }

  /// Updates the top frame's mutable scalar state and active segment.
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

  /// Updates the top frame's stage without changing its count or segment.
  func write_top_stage(self: *mut Decoder<'a>, stage: u8) {
    let frame = match (*self).frames.last_mut() {
      Option::Some(frame) => frame,
      Option::None => return,
    };
    (*frame).stage = stage;
  }

  /// Updates the top frame's active path segment.
  func write_top_segment(self: *mut Decoder<'a>, segment: Option<PathSegment>) {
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

  /// Pops the top frame.
  func pop_frame(self: *mut Decoder<'a>) -> Result<(), Error> {
    match (*self).frames.pop() {
      Option::Some(_) => Result::Ok(()),
      Option::None => Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "decoder frame stack is empty",
      )),
    }
  }

  /// Prepares the parent frame for one value and returns whether it is a map
  /// key. Advances map/struct separators as a side effect.
  func prepare_value(self: *mut Decoder<'a>) -> Result<bool, Error> {
    if (*self).frames.len() == 0usize {
      if (*self).started_root {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "decoder already started a root value",
        ));
      }
      (*self).started_root = true;
      return Result::Ok(false);
    }
    let info = (*self).read_top_frame();
    let (kind, stage, count, declared, shape, start) = info;
    let _ = declared;
    let _ = shape;
    let _ = start;
    if kind == FRAME_OPTION {
      if stage != STAGE_D_OPTION_EXPECT {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "option payload is not expected here",
        ));
      }
      (*self).write_top_stage(STAGE_D_OPTION_AFTER);
      return Result::Ok(false);
    }
    if kind == FRAME_SEQ {
      if stage != STAGE_D_SEQ_VALUE_PENDING {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "sequence element is not expected here",
        ));
      }
      (*self).write_top_stage(STAGE_D_SEQ_AFTER);
      return Result::Ok(false);
    }
    if kind == FRAME_MAP {
      if stage == STAGE_D_MAP_KEY_PENDING {
        (*self).write_top_stage(STAGE_D_MAP_COLON);
        return Result::Ok(true);
      }
      if stage == STAGE_D_MAP_COLON {
        (*self).skip_whitespace();
        (*self).check_token_start()?;
        let bytes = (*self).input.as_bytes();
        let position = (*self).position;
        if position >= bytes.len() {
          return Result::Err((*self).make_error_at(
            ErrorKind::UnexpectedEnd,
            position,
            "unexpected end of input",
          ));
        }
        if bytes[position] != 58u8 {
          return Result::Err((*self).make_error_at(
            ErrorKind::Syntax,
            position,
            "expected ':' after map key",
          ));
        }
        (*self).position = position + 1usize;
        (*self).skip_whitespace();
        (*self).check_token_start()?;
        (*self).write_top_frame(
          STAGE_D_MAP_AFTER,
          count,
          Option::Some(PathSegment::MapValue(count - 1usize)),
        );
        return Result::Ok(false);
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
      (*self).skip_whitespace();
      (*self).check_token_start()?;
      let bytes = (*self).input.as_bytes();
      let position = (*self).position;
      if position >= bytes.len() {
        return Result::Err((*self).make_error_at(
          ErrorKind::UnexpectedEnd,
          position,
          "unexpected end of input",
        ));
      }
      if bytes[position] != 58u8 {
        return Result::Err((*self).make_error_at(
          ErrorKind::Syntax,
          position,
          "expected ':' after struct field name",
        ));
      }
      (*self).position = position + 1usize;
      (*self).skip_whitespace();
      (*self).check_token_start()?;
      (*self).write_top_stage(STAGE_D_STRUCT_AFTER);
      return Result::Ok(false);
    }
    if kind == FRAME_VARIANT {
      if stage != STAGE_D_VARIANT_NEWTYPE_EXPECT {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "variant payload is not expected here",
        ));
      }
      (*self).write_top_stage(STAGE_D_VARIANT_AFTER);
      return Result::Ok(false);
    }
    Result::Err((*self).make_error(
      ErrorKind::InvalidState,
      "decoder frame is in an invalid state",
    ))
  }

  /// Requires the current token to start with `expected` or diagnoses a type
  /// mismatch or malformed token.
  func expect_value_byte(
    self: *Decoder<'a>,
    expected: u8,
    type_message: *str,
  ) -> Result<usize, Error> {
    let bytes = (*self).input.as_bytes();
    let start = (*self).position;
    if start >= bytes.len() {
      return Result::Err((*self).make_error_at(
        ErrorKind::UnexpectedEnd,
        start,
        "unexpected end of input",
      ));
    }
    let first = bytes[start];
    if first == expected {
      return Result::Ok(start);
    }
    if is_json_value_start(first) {
      return Result::Err((*self).make_error_at(
        ErrorKind::TypeMismatch,
        start,
        type_message,
      ));
    }
    Result::Err((*self).make_error_at(
      ErrorKind::Syntax,
      start,
      "invalid JSON token",
    ))
  }

  /// Consumes `[` and pushes a sequence frame after the parent was prepared.
  func begin_seq_after_prepare(self: *mut Decoder<'a>) -> Result<(), Error> {
    (*self).skip_whitespace();
    (*self).check_token_start()?;
    let start = (*self).expect_value_byte(91u8, "expected array")?;
    (*self).position = start + 1usize;
    (*self).push_frame(make_frame(
      FRAME_SEQ,
      Option::None,
      STAGE_D_SEQ_ENTRY,
      VariantShape::Unit,
    ))
  }

  /// Consumes `{` and pushes a map frame after the parent was prepared.
  func begin_map_after_prepare(self: *mut Decoder<'a>) -> Result<(), Error> {
    (*self).skip_whitespace();
    (*self).check_token_start()?;
    let start = (*self).expect_value_byte(123u8, "expected object")?;
    (*self).position = start + 1usize;
    (*self).push_frame(make_frame(
      FRAME_MAP,
      Option::None,
      STAGE_D_MAP_ENTRY,
      VariantShape::Unit,
    ))
  }

  /// Begins an `Option` body after the parent was prepared.
  func begin_option_after_prepare(self: *mut Decoder<'a>) -> Result<bool, Error> {
    (*self).check_depth()?;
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
    if bytes[start] != 110u8 {
      (*self).push_frame(make_frame(
        FRAME_OPTION,
        Option::None,
        STAGE_D_OPTION_EXPECT,
        VariantShape::Unit,
      ))?;
      return Result::Ok(true);
    }
    (*self).parse_literal("null", "expected null", ErrorKind::Syntax)?;
    Result::Ok(false)
  }

  /// Requires `]` and pops the sequence frame.
  func finish_seq_frame(self: *mut Decoder<'a>) -> Result<(), Error> {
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
    if (*frame).stage != STAGE_D_SEQ_CLOSED_PENDING {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "sequence is not ready to close",
      ));
    }
    let count = (*frame).count;
    let declared = (*frame).declared;
    match declared {
      Option::Some(len) => {
        if count != len {
          return Result::Err((*self).make_error_at(
            ErrorKind::Syntax,
            (*self).position,
            "tuple length does not match",
          ));
        }
      }
      Option::None => {}
    }
    (*self).skip_whitespace();
    (*self).check_token_start()?;
    let start = (*self).expect_value_byte(93u8, "expected ',' or ']'")?;
    (*self).position = start + 1usize;
    (*self).pop_frame()
  }

  /// Requires `}` and pops the map frame.
  func finish_map_frame(self: *mut Decoder<'a>) -> Result<(), Error> {
    let frame = match (*self).frames.last_mut() {
      Option::Some(frame) => frame,
      Option::None => {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "no map is open",
        ));
      }
    };
    if (*frame).kind != FRAME_MAP {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "open frame is not a map",
      ));
    }
    if (*frame).stage != STAGE_D_MAP_CLOSED_PENDING {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "map is not ready to close",
      ));
    }
    (*self).skip_whitespace();
    (*self).check_token_start()?;
    let start = (*self).expect_value_byte(125u8, "expected ',' or '}'")?;
    (*self).position = start + 1usize;
    (*self).pop_frame()
  }

  /// Advances to the next sequence element, or marks the sequence closed.
  func advance_seq(self: *mut Decoder<'a>) -> Result<bool, Error> {
    if (*self).frames.len() == 0usize {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "no sequence is open",
      ));
    }
    let info = (*self).read_top_frame();
    let (kind, stage, count, declared, shape, start_offset) = info;
    let _ = shape;
    let _ = start_offset;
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
    let after = stage == STAGE_D_SEQ_AFTER;
    if after {
      (*self).write_top_segment(Option::None);
    }
    (*self).skip_whitespace();
    (*self).check_token_start()?;
    let bytes = (*self).input.as_bytes();
    let length = bytes.len();
    let mut start = (*self).position;
    if start >= length {
      return Result::Err((*self).make_error_at(
        ErrorKind::UnexpectedEnd,
        start,
        "unexpected end of input",
      ));
    }
    if after && bytes[start] == 93u8 {
      (*self).write_top_stage(STAGE_D_SEQ_CLOSED_PENDING);
      return Result::Ok(false);
    }
    if after {
      if bytes[start] != 44u8 {
        return Result::Err((*self).make_error_at(
          ErrorKind::Syntax,
          start,
          "expected ',' or ']' in array",
        ));
      }
      (*self).position = start + 1usize;
      (*self).skip_whitespace();
      (*self).check_token_start()?;
      start = (*self).position;
      if start >= length {
        return Result::Err((*self).make_error_at(
          ErrorKind::UnexpectedEnd,
          start,
          "unexpected end of input",
        ));
      }
      if bytes[start] == 93u8 {
        return Result::Err((*self).make_error_at(
          ErrorKind::Syntax,
          start,
          "trailing comma in array",
        ));
      }
    } else if bytes[start] == 93u8 {
      (*self).write_top_stage(STAGE_D_SEQ_CLOSED_PENDING);
      return Result::Ok(false);
    }
    match declared {
      Option::Some(len) => {
        if count >= len {
          return Result::Err((*self).make_error_at(
            ErrorKind::Syntax,
            start,
            "tuple has too many elements",
          ));
        }
      }
      Option::None => {
        if count >= (*self).limits.max_collection {
          return Result::Err((*self).make_error_at(
            ErrorKind::LengthLimit,
            start,
            "collection exceeds max_collection",
          ));
        }
      }
    }
    (*self).write_top_frame(
      STAGE_D_SEQ_VALUE_PENDING,
      count + 1usize,
      Option::Some(PathSegment::Index(count)),
    );
    Result::Ok(true)
  }

  /// Advances to the next map entry, or marks the map closed.
  func advance_map(self: *mut Decoder<'a>) -> Result<bool, Error> {
    if (*self).frames.len() == 0usize {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "no map is open",
      ));
    }
    let info = (*self).read_top_frame();
    let (kind, stage, count, declared, shape, start_offset) = info;
    let _ = declared;
    let _ = shape;
    let _ = start_offset;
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
    let after = stage == STAGE_D_MAP_AFTER;
    if after {
      (*self).write_top_segment(Option::None);
    }
    (*self).skip_whitespace();
    (*self).check_token_start()?;
    let bytes = (*self).input.as_bytes();
    let length = bytes.len();
    let mut start = (*self).position;
    if start >= length {
      return Result::Err((*self).make_error_at(
        ErrorKind::UnexpectedEnd,
        start,
        "unexpected end of input",
      ));
    }
    if after && bytes[start] == 125u8 {
      (*self).write_top_stage(STAGE_D_MAP_CLOSED_PENDING);
      return Result::Ok(false);
    }
    if after {
      if bytes[start] != 44u8 {
        return Result::Err((*self).make_error_at(
          ErrorKind::Syntax,
          start,
          "expected ',' or '}' in object",
        ));
      }
      (*self).position = start + 1usize;
      (*self).skip_whitespace();
      (*self).check_token_start()?;
      start = (*self).position;
      if start >= length {
        return Result::Err((*self).make_error_at(
          ErrorKind::UnexpectedEnd,
          start,
          "unexpected end of input",
        ));
      }
      if bytes[start] == 125u8 {
        return Result::Err((*self).make_error_at(
          ErrorKind::Syntax,
          start,
          "trailing comma in object",
        ));
      }
    } else if bytes[start] == 125u8 {
      (*self).write_top_stage(STAGE_D_MAP_CLOSED_PENDING);
      return Result::Ok(false);
    }
    if count >= (*self).limits.max_collection {
      return Result::Err((*self).make_error_at(
        ErrorKind::LengthLimit,
        start,
        "collection exceeds max_collection",
      ));
    }
    (*self).write_top_frame(
      STAGE_D_MAP_KEY_PENDING,
      count + 1usize,
      Option::Some(PathSegment::MapKey(count)),
    );
    Result::Ok(true)
  }

  /// Consumes `{` and pushes a named-struct frame.
  func begin_struct_frame(
    self: *mut Decoder<'a>,
    name: *str,
    len: usize,
  ) -> Result<(), Error> {
    let _ = name;
    (*self).skip_whitespace();
    (*self).check_token_start()?;
    let start = (*self).expect_value_byte(123u8, "expected object")?;
    (*self).position = start + 1usize;
    (*self).push_frame(make_frame(
      FRAME_STRUCT,
      Option::Some(len),
      STAGE_D_STRUCT_BOUNDARY,
      VariantShape::Unit,
    ))
  }

  /// Advances to the next named-struct field, or marks the struct closed.
  func advance_struct(self: *mut Decoder<'a>) -> Result<bool, Error> {
    if (*self).frames.len() == 0usize {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "no struct is open",
      ));
    }
    let info = (*self).read_top_frame();
    let (kind, stage, count, declared, shape, start_offset) = info;
    let _ = declared;
    let _ = shape;
    let _ = start_offset;
    if kind != FRAME_STRUCT {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "open frame is not a struct",
      ));
    }
    if stage != STAGE_D_STRUCT_BOUNDARY && stage != STAGE_D_STRUCT_AFTER {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "struct is in an invalid state",
      ));
    }
    let after = stage == STAGE_D_STRUCT_AFTER;
    (*self).write_top_segment(Option::None);
    (*self).skip_whitespace();
    (*self).check_token_start()?;
    let bytes = (*self).input.as_bytes();
    let length = bytes.len();
    let mut start = (*self).position;
    if start >= length {
      return Result::Err((*self).make_error_at(
        ErrorKind::UnexpectedEnd,
        start,
        "unexpected end of input",
      ));
    }
    if after && bytes[start] == 125u8 {
      (*self).write_top_stage(STAGE_D_STRUCT_CLOSED_PENDING);
      return Result::Ok(false);
    }
    if after {
      if bytes[start] != 44u8 {
        return Result::Err((*self).make_error_at(
          ErrorKind::Syntax,
          start,
          "expected ',' or '}' in struct",
        ));
      }
      (*self).position = start + 1usize;
      (*self).skip_whitespace();
      (*self).check_token_start()?;
      start = (*self).position;
      if start >= length {
        return Result::Err((*self).make_error_at(
          ErrorKind::UnexpectedEnd,
          start,
          "unexpected end of input",
        ));
      }
      if bytes[start] == 125u8 {
        return Result::Err((*self).make_error_at(
          ErrorKind::Syntax,
          start,
          "trailing comma in struct",
        ));
      }
    } else if bytes[start] == 125u8 {
      (*self).write_top_stage(STAGE_D_STRUCT_CLOSED_PENDING);
      return Result::Ok(false);
    }
    if count >= (*self).limits.max_collection {
      return Result::Err((*self).make_error_at(
        ErrorKind::LengthLimit,
        start,
        "collection exceeds max_collection",
      ));
    }
    (*self).write_top_frame(
      STAGE_D_STRUCT_FIELD_PENDING,
      count + 1usize,
      Option::None,
    );
    Result::Ok(true)
  }

  /// Reads the next struct field name and activates its path segment.
  func read_struct_field_name(self: *mut Decoder<'a>) -> Result<FieldName, Error> {
    if (*self).frames.len() == 0usize {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "no struct is open",
      ));
    }
    let info = (*self).read_top_frame();
    let (kind, stage, count, declared, shape, start_offset) = info;
    let _ = declared;
    let _ = shape;
    let _ = start_offset;
    if kind != FRAME_STRUCT || stage != STAGE_D_STRUCT_FIELD_PENDING {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "struct field name is not expected here",
      ));
    }
    let parsed = (*self).parse_string_token(true)?;
    let (text, start) = parsed;
    let owned = match String::from_str(text.as_str()) {
      Result::Ok(copy) => copy,
      Result::Err(_) => {
        return Result::Err((*self).make_error_at(
          ErrorKind::AllocationFailed,
          start,
          "failed to allocate struct field path",
        ));
      }
    };
    (*self).write_top_frame(
      STAGE_D_STRUCT_VALUE_PENDING,
      count,
      Option::Some(PathSegment::Field(owned)),
    );
    Result::Ok(FieldName::from_owned(text))
  }

  /// Requires `}` and pops the named struct.
  func finish_struct_frame(self: *mut Decoder<'a>) -> Result<(), Error> {
    let frame = match (*self).frames.last_mut() {
      Option::Some(frame) => frame,
      Option::None => {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "no struct is open",
        ));
      }
    };
    if (*frame).kind != FRAME_STRUCT {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "open frame is not a struct",
      ));
    }
    let stage = (*frame).stage;
    if stage != STAGE_D_STRUCT_CLOSED_PENDING && stage != STAGE_D_STRUCT_AFTER {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "struct is not ready to close",
      ));
    }
    (*self).skip_whitespace();
    (*self).check_token_start()?;
    let start = (*self).expect_value_byte(125u8, "expected ',' or '}'")?;
    (*self).position = start + 1usize;
    (*self).pop_frame()
  }

  /// Reads an enum variant tag, returning its decoded name.
  func read_variant_tag(self: *mut Decoder<'a>) -> Result<String, Error> {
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
    (*self).check_depth()?;
    if first == 34u8 {
      let parsed = (*self).parse_string_token(true)?;
      let (name, name_start) = parsed;
      let owned = match String::from_str(name.as_str()) {
        Result::Ok(copy) => copy,
        Result::Err(_) => {
          return Result::Err((*self).make_error_at(
            ErrorKind::AllocationFailed,
            name_start,
            "failed to allocate variant path",
          ));
        }
      };
      let mut frame = make_frame(
        FRAME_VARIANT,
        Option::None,
        STAGE_D_VARIANT_UNIT_STRING,
        VariantShape::Unit,
      );
      frame.segment = Option::Some(PathSegment::Variant(owned));
      frame.start = name_start;
      (*self).push_frame(frame)?;
      return Result::Ok(name);
    }
    if first == 123u8 {
      (*self).position = start + 1usize;
      (*self).skip_whitespace();
      (*self).check_token_start()?;
      let parsed = (*self).parse_string_token(true)?;
      let (name, name_start) = parsed;
      (*self).skip_whitespace();
      (*self).check_token_start()?;
      let current = (*self).position;
      if current >= length {
        return Result::Err((*self).make_error_at(
          ErrorKind::UnexpectedEnd,
          current,
          "unexpected end of input",
        ));
      }
      if bytes[current] != 58u8 {
        return Result::Err((*self).make_error_at(
          ErrorKind::Syntax,
          current,
          "expected ':' after variant name",
        ));
      }
      (*self).position = current + 1usize;
      let owned = match String::from_str(name.as_str()) {
        Result::Ok(copy) => copy,
        Result::Err(_) => {
          return Result::Err((*self).make_error_at(
            ErrorKind::AllocationFailed,
            name_start,
            "failed to allocate variant path",
          ));
        }
      };
      let mut frame = make_frame(
        FRAME_VARIANT,
        Option::None,
        STAGE_D_VARIANT_OBJECT_OPEN,
        VariantShape::Unit,
      );
      frame.segment = Option::Some(PathSegment::Variant(owned));
      frame.start = name_start;
      (*self).push_frame(frame)?;
      return Result::Ok(name);
    }
    if is_json_value_start(first) {
      return Result::Err((*self).make_error_at(
        ErrorKind::TypeMismatch,
        start,
        "expected enum variant",
      ));
    }
    Result::Err((*self).make_error_at(
      ErrorKind::Syntax,
      start,
      "invalid JSON token",
    ))
  }

  /// Validates and starts the payload framing of the matched variant shape.
  func start_variant_payload(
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
    let (kind, stage, count, declared, current_shape, start_offset) = info;
    let _ = count;
    let _ = declared;
    let _ = current_shape;
    let _ = start_offset;
    if kind != FRAME_VARIANT {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "open frame is not a variant",
      ));
    }
    if stage != STAGE_D_VARIANT_UNIT_STRING && stage != STAGE_D_VARIANT_OBJECT_OPEN {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "variant payload was already started",
      ));
    }
    if shape == VariantShape::Unit {
      if len != 0usize {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "unit variant length must be zero",
        ));
      }
      if stage == STAGE_D_VARIANT_OBJECT_OPEN {
        return Result::Err((*self).make_error(
          ErrorKind::TypeMismatch,
          "unit variant must be encoded as a string",
        ));
      }
      (*self).write_top_variant(VariantShape::Unit, STAGE_D_VARIANT_UNIT_DONE);
      return Result::Ok(());
    }
    if stage == STAGE_D_VARIANT_UNIT_STRING {
      return Result::Err((*self).make_error(
        ErrorKind::TypeMismatch,
        "variant with payload must be encoded as an object",
      ));
    }
    if shape == VariantShape::Newtype {
      if len != 1usize {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "newtype variant length must be one",
        ));
      }
      (*self).write_top_variant(VariantShape::Newtype, STAGE_D_VARIANT_NEWTYPE_EXPECT);
      return Result::Ok(());
    }
    (*self).skip_whitespace();
    (*self).check_token_start()?;
    let bytes = (*self).input.as_bytes();
    let start = (*self).position;
    if start >= bytes.len() {
      return Result::Err((*self).make_error_at(
        ErrorKind::UnexpectedEnd,
        start,
        "unexpected end of input",
      ));
    }
    if shape == VariantShape::Tuple {
      if bytes[start] != 91u8 {
        if is_json_value_start(bytes[start]) {
          return Result::Err((*self).make_error_at(
            ErrorKind::TypeMismatch,
            start,
            "expected array for tuple variant",
          ));
        }
        return Result::Err((*self).make_error_at(
          ErrorKind::Syntax,
          start,
          "invalid JSON token",
        ));
      }
      (*self).position = start + 1usize;
      (*self).write_top_variant(VariantShape::Tuple, STAGE_D_VARIANT_PAYLOAD_STARTED);
      (*self).push_frame(make_frame(
        FRAME_SEQ,
        Option::Some(len),
        STAGE_D_SEQ_ENTRY,
        VariantShape::Unit,
      ))?;
      return Result::Ok(());
    }
    if bytes[start] != 123u8 {
      if is_json_value_start(bytes[start]) {
        return Result::Err((*self).make_error_at(
          ErrorKind::TypeMismatch,
          start,
          "expected object for struct variant",
        ));
      }
      return Result::Err((*self).make_error_at(
        ErrorKind::Syntax,
        start,
        "invalid JSON token",
      ));
    }
    (*self).position = start + 1usize;
    (*self).write_top_variant(VariantShape::Struct, STAGE_D_VARIANT_PAYLOAD_STARTED);
    (*self).push_frame(make_frame(
      FRAME_STRUCT,
      Option::Some(len),
      STAGE_D_STRUCT_BOUNDARY,
      VariantShape::Unit,
    ))
  }

  /// Closes the variant frame and its JSON object delimiter when present.
  func finish_variant_frame(self: *mut Decoder<'a>) -> Result<(), Error> {
    let frame = match (*self).frames.last_mut() {
      Option::Some(frame) => frame,
      Option::None => {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "no variant is open",
        ));
      }
    };
    if (*frame).kind != FRAME_VARIANT {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "open frame is not a variant",
      ));
    }
    let shape = (*frame).shape;
    let stage = (*frame).stage;
    if shape == VariantShape::Unit {
      if stage != STAGE_D_VARIANT_UNIT_DONE {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "unit variant is not ready to close",
        ));
      }
      return (*self).pop_frame();
    }
    if shape == VariantShape::Newtype {
      if stage != STAGE_D_VARIANT_AFTER {
        return Result::Err((*self).make_error(
          ErrorKind::InvalidState,
          "newtype variant payload is incomplete",
        ));
      }
      (*self).skip_whitespace();
      (*self).check_token_start()?;
      let start = (*self).expect_value_byte(125u8, "expected ',' or '}'")?;
      (*self).position = start + 1usize;
      return (*self).pop_frame();
    }
    if stage != STAGE_D_VARIANT_PAYLOAD_STARTED {
      return Result::Err((*self).make_error(
        ErrorKind::InvalidState,
        "variant payload is incomplete",
      ));
    }
    (*self).skip_whitespace();
    (*self).check_token_start()?;
    let start = (*self).expect_value_byte(125u8, "expected ',' or '}'")?;
    (*self).position = start + 1usize;
    (*self).pop_frame()
  }

  /// Skips and validates one complete JSON value with the active limits.
  func skip_one_value(self: *mut Decoder<'a>) -> Result<(), Error> {
    let is_key = (*self).prepare_value()?;
    if is_key {
      return Result::Err((*self).make_error(
        ErrorKind::UnsupportedMapKey,
        "composite map keys are not supported in JSON",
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
    let first = bytes[start];
    if first == 34u8 {
      let _ = (*self).parse_string_token(true)?;
      return Result::Ok(());
    }
    if first == 116u8 {
      (*self).parse_literal("true", "expected value", ErrorKind::Syntax)?;
      return Result::Ok(());
    }
    if first == 102u8 {
      (*self).parse_literal("false", "expected value", ErrorKind::Syntax)?;
      return Result::Ok(());
    }
    if first == 110u8 {
      (*self).parse_literal("null", "expected value", ErrorKind::Syntax)?;
      return Result::Ok(());
    }
    if first == 45u8 || is_ascii_digit(first) {
      let scanned = (*self).scan_number()?;
      let (_, end, _) = scanned;
      (*self).position = end;
      return Result::Ok(());
    }
    if first == 91u8 {
      (*self).begin_seq_after_prepare()?;
      while (*self).advance_seq()? {
        (*self).skip_one_value()?;
      }
      return (*self).finish_seq_frame();
    }
    if first == 123u8 {
      (*self).begin_map_after_prepare()?;
      while (*self).advance_map()? {
        let is_member_key = (*self).prepare_value()?;
        if !is_member_key {
          return Result::Err((*self).make_error(
            ErrorKind::InvalidState,
            "map key was not prepared",
          ));
        }
        let _ = (*self).parse_string_token(true)?;
        (*self).skip_one_value()?;
      }
      return (*self).finish_map_frame();
    }
    Result::Err((*self).make_error_at(
      ErrorKind::Syntax,
      start,
      "invalid JSON token",
    ))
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
    match base {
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
    let (line, column) = position_in_bytes((*self).input.as_bytes(), offset);
    Error::with_context(
      kind,
      offset,
      Option::Some(line),
      Option::Some(column),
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

  /// Builds a duplicate-field error at the current field path.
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

  /// Builds an unknown-variant error at the variant name offset.
  func unknown_variant_error(
    self: *Decoder<'a>,
    enum_name: *str,
    variant_name: *str,
  ) -> Error {
    let message = match messages::unknown_variant(enum_name, variant_name) {
      Result::Ok(text) => text,
      Result::Err(_) => return Error::new(ErrorKind::AllocationFailed),
    };
    let mut offset = (*self).position;
    if (*self).frames.len() > 0usize {
      let frames = (*self).frames.as_slice();
      let top = &(*frames)[(*self).frames.len() - 1usize];
      if (*top).kind == FRAME_VARIANT {
        offset = (*top).start;
      }
    }
    (*self).make_error_at(ErrorKind::UnknownVariant, offset, message.as_str())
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
