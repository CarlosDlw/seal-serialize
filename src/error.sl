//! Typed serialization errors with positions and structural paths.
//!
//! Every fallible operation returns `Result<T, Error>`. An `Error` owns a
//! stable [`ErrorKind`], a byte offset, optional JSON line and column numbers,
//! an optional structural path, and an optional diagnostic message. All owned
//! text is copied fallibly; error construction never panics if a copy cannot
//! be allocated.

module error;

use std::error::Error as StdError;
use std::fmt::Developer;
use std::fmt::Error as FmtError;
use std::fmt::Format;
use std::fmt::Formatter;
use std::fmt::Human;
use std::option::Option;
use std::result::Result;
use std::string::String;

/// The stable category of a serialization failure.
public enum ErrorKind {
  /// Malformed input structure or token syntax.
  Syntax,
  /// Input ended before a complete value could be read.
  UnexpectedEnd,
  /// Extra data followed a complete top-level value.
  TrailingData,
  /// Bytes were not valid UTF-8.
  InvalidUtf8,
  /// A number token had invalid grammar or an invalid target conversion.
  InvalidNumber,
  /// A number was outside the target type's range or became non-finite.
  NumberOutOfRange,
  /// A boolean token or payload was invalid.
  InvalidBool,
  /// A character was a surrogate, out of range, or not a single scalar.
  InvalidChar,
  /// A binary value tag is not assigned by the format.
  InvalidTag,
  /// A valid tag or token had a different type than expected.
  TypeMismatch,
  /// An enum variant name or index is not part of the target enum.
  UnknownVariant,
  /// A binary header magic did not match the format.
  InvalidMagic,
  /// A binary header version is not supported.
  UnsupportedVersion,
  /// A binary varint was truncated, non-canonical, or overflowing.
  InvalidVarint,
  /// Nesting exceeded `Limits::max_depth`.
  DepthLimit,
  /// A length or count exceeded `Limits` or input bounds.
  LengthLimit,
  /// A required struct field was absent.
  MissingField,
  /// A struct field appeared more than once.
  DuplicateField,
  /// A struct field was not part of the target and unknown fields are denied.
  UnknownField,
  /// A map key or set element was duplicated.
  DuplicateKey,
  /// A map key type is not supported by the JSON format.
  UnsupportedMapKey,
  /// A value cannot be represented in the selected format.
  UnsupportedValue,
  /// An allocation failed while producing output or an owned value.
  AllocationFailed,
  /// An encoder or decoder method was called in an invalid state.
  InvalidState,
  /// A caller-supplied error category with a custom message.
  Custom,
}

impl Copy for ErrorKind {}

impl Clone for ErrorKind {
  func clone(self: *ErrorKind) -> ErrorKind {
    *self
  }
}

impl PartialEq for ErrorKind {
  func eq(self: *ErrorKind, other: *ErrorKind) -> bool {
    (*self).name() == (*other).name()
  }
}

impl Eq for ErrorKind {}

impl ErrorKind {
  /// Returns the stable developer-facing name of this kind.
  public func name(self: *ErrorKind) -> *str {
    match *self {
      ErrorKind::Syntax => "Syntax",
      ErrorKind::UnexpectedEnd => "UnexpectedEnd",
      ErrorKind::TrailingData => "TrailingData",
      ErrorKind::InvalidUtf8 => "InvalidUtf8",
      ErrorKind::InvalidNumber => "InvalidNumber",
      ErrorKind::NumberOutOfRange => "NumberOutOfRange",
      ErrorKind::InvalidBool => "InvalidBool",
      ErrorKind::InvalidChar => "InvalidChar",
      ErrorKind::InvalidTag => "InvalidTag",
      ErrorKind::TypeMismatch => "TypeMismatch",
      ErrorKind::UnknownVariant => "UnknownVariant",
      ErrorKind::InvalidMagic => "InvalidMagic",
      ErrorKind::UnsupportedVersion => "UnsupportedVersion",
      ErrorKind::InvalidVarint => "InvalidVarint",
      ErrorKind::DepthLimit => "DepthLimit",
      ErrorKind::LengthLimit => "LengthLimit",
      ErrorKind::MissingField => "MissingField",
      ErrorKind::DuplicateField => "DuplicateField",
      ErrorKind::UnknownField => "UnknownField",
      ErrorKind::DuplicateKey => "DuplicateKey",
      ErrorKind::UnsupportedMapKey => "UnsupportedMapKey",
      ErrorKind::UnsupportedValue => "UnsupportedValue",
      ErrorKind::AllocationFailed => "AllocationFailed",
      ErrorKind::InvalidState => "InvalidState",
      ErrorKind::Custom => "Custom",
    }
  }
}

impl Format<Human> for ErrorKind {
  func fmt(self: *ErrorKind, f: *mut Formatter) -> Result<(), FmtError> {
    f.text((*self).name())
  }
}

impl Format<Developer> for ErrorKind {
  func fmt(self: *ErrorKind, f: *mut Formatter) -> Result<(), FmtError> {
    f.text("ErrorKind::")?;
    f.text((*self).name())
  }
}

/// A serialization error: a stable kind, a byte offset, optional JSON position,
/// optional structural path, and an optional diagnostic message.
///
/// Human formatting is
/// `<kind>: <message> at byte <offset> (line <L>, column <C>) at <path>`,
/// where the message, line/column, and path parts are omitted when absent.
/// Developer formatting prints every field explicitly.
public struct Error {
  kind: ErrorKind,
  offset: usize,
  line: Option<usize>,
  column: Option<usize>,
  path: Option<String>,
  message: Option<String>,
}

impl Error {
  /// Creates an error with byte offset zero and no message, position, or path.
  public func new(kind: ErrorKind) -> Error {
    Error {
      kind: kind,
      offset: 0usize,
      line: Option::None,
      column: Option::None,
      path: Option::None,
      message: Option::None,
    }
  }

  /// Creates an error at `offset` with no message, line/column, or path.
  public func at(kind: ErrorKind, offset: usize) -> Error {
    Error {
      kind: kind,
      offset: offset,
      line: Option::None,
      column: Option::None,
      path: Option::None,
      message: Option::None,
    }
  }

  /// Creates an error with a 1-based JSON line and column.
  public func with_position(
    kind: ErrorKind,
    offset: usize,
    line: usize,
    column: usize,
  ) -> Error {
    Error {
      kind: kind,
      offset: offset,
      line: Option::Some(line),
      column: Option::Some(column),
      path: Option::None,
      message: Option::None,
    }
  }

  /// Creates an error with a Seal-owned copy of `message`.
  ///
  /// An empty message is treated as absent. If the copy cannot be allocated,
  /// the result is `ErrorKind::AllocationFailed` with no message.
  public func with_message(kind: ErrorKind, message: *str) -> Error {
    match copy_text(message) {
      Result::Ok(Option::Some(text)) => Error {
        kind: kind,
        offset: 0usize,
        line: Option::None,
        column: Option::None,
        path: Option::None,
        message: Option::Some(text),
      },
      Result::Ok(Option::None) => Error {
        kind: kind,
        offset: 0usize,
        line: Option::None,
        column: Option::None,
        path: Option::None,
        message: Option::None,
      },
      Result::Err(_) => Error::allocation_failed(),
    }
  }

  /// Creates an error from fully specified optional context.
  ///
  /// `path` and `message` are copied into owned strings. An empty path or
  /// message is treated as absent. If either copy cannot be allocated, the
  /// result is `ErrorKind::AllocationFailed` with no extra context.
  public func with_context(
    kind: ErrorKind,
    offset: usize,
    line: Option<usize>,
    column: Option<usize>,
    path: Option<*str>,
    message: Option<*str>,
  ) -> Error {
    let owned_path = match path {
      Option::Some(text) => match copy_text(text) {
        Result::Ok(copied) => copied,
        Result::Err(_) => return Error::allocation_failed(),
      },
      Option::None => Option::None,
    };
    let owned_message = match message {
      Option::Some(text) => match copy_text(text) {
        Result::Ok(copied) => copied,
        Result::Err(_) => return Error::allocation_failed(),
      },
      Option::None => Option::None,
    };
    Error {
      kind: kind,
      offset: offset,
      line: line,
      column: column,
      path: owned_path,
      message: owned_message,
    }
  }

  /// Returns the error category.
  public func kind(self: *Error) -> ErrorKind {
    (*self).kind
  }

  /// Returns the byte offset of the failing input or output position.
  public func offset(self: *Error) -> usize {
    (*self).offset
  }

  /// Returns the 1-based JSON line number, when available.
  public func line(self: *Error) -> Option<usize> {
    (*self).line
  }

  /// Returns the 1-based JSON column number in Unicode scalars, when available.
  public func column(self: *Error) -> Option<usize> {
    (*self).column
  }

  /// Returns the structural path of the failing field or element, when present.
  public func path(self: *Error) -> Option<*str> {
    match (*self).path.as_ref() {
      Option::Some(text) => Option::Some((*text).as_str()),
      Option::None => Option::None,
    }
  }

  /// Returns the diagnostic message, when present.
  public func message(self: *Error) -> Option<*str> {
    match (*self).message.as_ref() {
      Option::Some(text) => Option::Some((*text).as_str()),
      Option::None => Option::None,
    }
  }

  /// Reports whether this error has the given kind.
  public func is(self: *Error, kind: ErrorKind) -> bool {
    (*self).kind == kind
  }

  internal func allocation_failed() -> Error {
    Error {
      kind: ErrorKind::AllocationFailed,
      offset: 0usize,
      line: Option::None,
      column: Option::None,
      path: Option::None,
      message: Option::None,
    }
  }
}

/// Copies a string view, treating an empty view as absent.
///
/// Returns `Ok(None)` for an empty view, `Ok(Some(text))` for an owned copy,
/// and `Err(())` when allocation fails.
func copy_text(text: *str) -> Result<Option<String>, ()> {
  if text.is_empty() {
    return Result::Ok(Option::None);
  }
  match String::from_str(text) {
    Result::Ok(copied) => Result::Ok(Option::Some(copied)),
    Result::Err(_) => Result::Err(()),
  }
}

/// Writes an optional 1-based line/column annotation for human formatting.
func write_position(
  f: *mut Formatter,
  line: Option<usize>,
  column: Option<usize>,
) -> Result<(), FmtError> {
  match line {
    Option::Some(value) => match column {
      Option::Some(column_value) => {
        f.text(" (line ")?;
        f.unsigned(value as u128, 64usize)?;
        f.text(", column ")?;
        f.unsigned(column_value as u128, 64usize)?;
        f.text(")")
      }
      Option::None => {
        f.text(" (line ")?;
        f.unsigned(value as u128, 64usize)?;
        f.text(")")
      }
    },
    Option::None => match column {
      Option::Some(column_value) => {
        f.text(" (column ")?;
        f.unsigned(column_value as u128, 64usize)?;
        f.text(")")
      }
      Option::None => Result::Ok(()),
    },
  }
}

/// Writes an optional position field for developer formatting.
func write_developer_option(
  f: *mut Formatter,
  value: Option<usize>,
) -> Result<(), FmtError> {
  match value {
    Option::Some(number) => {
      f.text("Some(")?;
      f.unsigned(number as u128, 64usize)?;
      f.text(")")
    }
    Option::None => f.text("None"),
  }
}

impl Format<Human> for Error {
  func fmt(self: *Error, f: *mut Formatter) -> Result<(), FmtError> {
    f.text((*self).kind.name())?;
    match (*self).message.as_ref() {
      Option::Some(text) => {
        f.text(": ")?;
        f.text((*text).as_str())?;
      }
      Option::None => {}
    }
    f.text(" at byte ")?;
    f.unsigned((*self).offset as u128, 64usize)?;
    write_position(f, (*self).line, (*self).column)?;
    match (*self).path.as_ref() {
      Option::Some(text) => {
        f.text(" at ")?;
        f.text((*text).as_str())?;
      }
      Option::None => {}
    }
    Result::Ok(())
  }
}

impl Format<Developer> for Error {
  func fmt(self: *Error, f: *mut Formatter) -> Result<(), FmtError> {
    f.text("Error { kind: ")?;
    f.text((*self).kind.name())?;
    f.text(", offset: ")?;
    f.unsigned((*self).offset as u128, 64usize)?;
    f.text(", line: ")?;
    write_developer_option(f, (*self).line)?;
    f.text(", column: ")?;
    write_developer_option(f, (*self).column)?;
    f.text(", path: ")?;
    match (*self).path.as_ref() {
      Option::Some(text) => {
        f.text("Some(")?;
        f.debug_text((*text).as_str())?;
        f.text(")")?;
      }
      Option::None => {
        f.text("None")?;
      }
    }
    f.text(", message: ")?;
    match (*self).message.as_ref() {
      Option::Some(text) => {
        f.text("Some(")?;
        f.debug_text((*text).as_str())?;
        f.text(")")?;
      }
      Option::None => {
        f.text("None")?;
      }
    }
    f.text(" }")
  }
}

impl<'a> StdError<'a> for Error {}
