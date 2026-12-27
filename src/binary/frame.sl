//! Structural frames and error-path construction for binary values.
//!
//! Each open wrapper or container keeps one active child path segment so an
//! error can report the complete structural path without building a string on
//! the success path.

module binary;

use ser::VariantShape;
use std::option::Option;
use std::result::Result;
use std::string::String;

const FRAME_OPTION: u8 = 1;

const STAGE_D_OPTION_EXPECT: u8 = 20;
const STAGE_D_OPTION_AFTER: u8 = 21;

const STAGE_E_OPTION_EXPECT: u8 = 60;
const STAGE_E_OPTION_AFTER: u8 = 61;

/// One active structural path segment.
enum PathSegment {
  /// Named struct field or named variant payload field.
  Field(String),
  /// Sequence or tuple element index.
  Index(usize),
  /// Enum variant payload prefix.
  Variant(String),
  /// Map key at an entry index.
  MapKey(usize),
  /// Map value at an entry index.
  MapValue(usize),
}

/// One open encoder or decoder frame.
struct Frame {
  kind: u8,
  declared: Option<usize>,
  count: usize,
  stage: u8,
  shape: VariantShape,
  segment: Option<PathSegment>,
  start: usize,
}

/// Appends literal text to a path, reporting allocation failure.
func append_path_text(path: *mut String, text: *str) -> Result<(), ()> {
  match (*path).try_push_str(text) {
    Result::Ok(()) => Result::Ok(()),
    Result::Err(_) => Result::Err(()),
  }
}

/// Appends one character to a path, reporting allocation failure.
func append_path_char(path: *mut String, value: char) -> Result<(), ()> {
  match (*path).try_push(value) {
    Result::Ok(()) => Result::Ok(()),
    Result::Err(_) => Result::Err(()),
  }
}

/// Appends an unsigned decimal index to a path.
func append_path_index(path: *mut String, value: usize) -> Result<(), ()> {
  if value == 0usize {
    return append_path_char(path, '0');
  }
  let digits: [char; 10] = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9'];
  let mut reversed: [char; 20] = ['0'; 20];
  let mut count: usize = 0;
  let mut remaining = value;
  while remaining > 0usize {
    reversed[count] = digits[remaining % 10usize];
    remaining /= 10usize;
    count += 1usize;
  }
  while count > 0usize {
    count -= 1usize;
    append_path_char(path, reversed[count])?;
  }
  Result::Ok(())
}

/// Appends one path segment to an accumulating path.
func append_path_segment(path: *mut String, segment: *PathSegment) -> Result<(), ()> {
  match segment {
    PathSegment::Field(name) => {
      append_path_text(path, ".")?;
      append_path_text(path, name.as_str())?;
    }
    PathSegment::Index(index) => {
      append_path_char(path, '[')?;
      append_path_index(path, index)?;
      append_path_char(path, ']')?;
    }
    PathSegment::Variant(name) => {
      append_path_text(path, "::")?;
      append_path_text(path, name.as_str())?;
    }
    PathSegment::MapKey(index) => {
      append_path_char(path, '[')?;
      append_path_index(path, index)?;
      append_path_text(path, "].key")?;
    }
    PathSegment::MapValue(index) => {
      append_path_char(path, '[')?;
      append_path_index(path, index)?;
      append_path_text(path, "].value")?;
    }
  }
  Result::Ok(())
}

/// Builds the complete path of the active frame stack.
///
/// Returns `Ok(None)` when no frame has an active segment. An allocation
/// failure returns `Err(())`; callers turn it into `AllocationFailed`.
func build_path(frames: *[Frame]) -> Result<Option<String>, ()> {
  let mut path = String::new();
  let mut index: usize = 0;
  let mut has_segment = false;
  while index < frames.len() {
    match (*frames)[index].segment.as_ref() {
      Option::Some(segment) => {
        append_path_segment(&mut path, segment)?;
        has_segment = true;
      }
      Option::None => {}
    }
    index += 1usize;
  }
  if has_segment {
    Result::Ok(Option::Some(path))
  } else {
    Result::Ok(Option::None)
  }
}

/// Creates a frame with no active path segment.
func make_frame(
  kind: u8,
  declared: Option<usize>,
  stage: u8,
  shape: VariantShape,
) -> Frame {
  Frame {
    kind: kind,
    declared: declared,
    count: 0usize,
    stage: stage,
    shape: shape,
    segment: Option::None,
    start: 0usize,
  }
}
