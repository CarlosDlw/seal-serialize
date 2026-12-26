// Integration tests run as a separate consumer package. They prove that the
// public error and limit API is reachable through the package alias and that
// its formatting, accessors, and constructors follow the documented contract.

use seal_serialize::Error;
use seal_serialize::ErrorKind;
use seal_serialize::Limits;
use seal_serialize::limits::DEFAULT_MAX_COLLECTION;
use seal_serialize::limits::DEFAULT_MAX_DEPTH;
use seal_serialize::limits::DEFAULT_MAX_NUMBER_BYTES;
use seal_serialize::limits::DEFAULT_MAX_STRING_BYTES;

@test
func error_kind_names_cover_every_variant() {
  assert_eq!(ErrorKind::Syntax.name(), "Syntax");
  assert_eq!(ErrorKind::UnexpectedEnd.name(), "UnexpectedEnd");
  assert_eq!(ErrorKind::TrailingData.name(), "TrailingData");
  assert_eq!(ErrorKind::InvalidUtf8.name(), "InvalidUtf8");
  assert_eq!(ErrorKind::InvalidNumber.name(), "InvalidNumber");
  assert_eq!(ErrorKind::NumberOutOfRange.name(), "NumberOutOfRange");
  assert_eq!(ErrorKind::InvalidBool.name(), "InvalidBool");
  assert_eq!(ErrorKind::InvalidChar.name(), "InvalidChar");
  assert_eq!(ErrorKind::InvalidTag.name(), "InvalidTag");
  assert_eq!(ErrorKind::TypeMismatch.name(), "TypeMismatch");
  assert_eq!(ErrorKind::UnknownVariant.name(), "UnknownVariant");
  assert_eq!(ErrorKind::InvalidMagic.name(), "InvalidMagic");
  assert_eq!(ErrorKind::UnsupportedVersion.name(), "UnsupportedVersion");
  assert_eq!(ErrorKind::InvalidVarint.name(), "InvalidVarint");
  assert_eq!(ErrorKind::DepthLimit.name(), "DepthLimit");
  assert_eq!(ErrorKind::LengthLimit.name(), "LengthLimit");
  assert_eq!(ErrorKind::MissingField.name(), "MissingField");
  assert_eq!(ErrorKind::DuplicateField.name(), "DuplicateField");
  assert_eq!(ErrorKind::UnknownField.name(), "UnknownField");
  assert_eq!(ErrorKind::DuplicateKey.name(), "DuplicateKey");
  assert_eq!(ErrorKind::UnsupportedMapKey.name(), "UnsupportedMapKey");
  assert_eq!(ErrorKind::UnsupportedValue.name(), "UnsupportedValue");
  assert_eq!(ErrorKind::AllocationFailed.name(), "AllocationFailed");
  assert_eq!(ErrorKind::InvalidState.name(), "InvalidState");
  assert_eq!(ErrorKind::Custom.name(), "Custom");
}

@test
func error_kind_is_copy_clone_and_comparable() {
  let original = ErrorKind::TypeMismatch;
  let copied = original;
  let cloned = original.clone();
  assert(original == copied);
  assert(copied == cloned);
  assert(original != ErrorKind::InvalidTag);
  assert_eq!(format!("{}", ErrorKind::Syntax).as_str(), "Syntax");
  assert_eq!(
    format!("{:?}", ErrorKind::InvalidNumber).as_str(),
    "ErrorKind::InvalidNumber",
  );
}

@test
func error_constructors_expose_kind_and_position() {
  let bare = Error::new(ErrorKind::Syntax);
  assert(bare.kind() == ErrorKind::Syntax);
  assert(bare.is(ErrorKind::Syntax));
  assert(!bare.is(ErrorKind::Custom));
  assert_eq!(bare.offset(), 0usize);
  match bare.line() {
    Option::Some(_) => panic("a bare error has no line"),
    Option::None => {}
  }
  match bare.column() {
    Option::Some(_) => panic("a bare error has no column"),
    Option::None => {}
  }
  match bare.path() {
    Option::Some(_) => panic("a bare error has no path"),
    Option::None => {}
  }
  match bare.message() {
    Option::Some(_) => panic("a bare error has no message"),
    Option::None => {}
  }

  let offset_error = Error::at(ErrorKind::UnexpectedEnd, 17usize);
  assert(offset_error.kind() == ErrorKind::UnexpectedEnd);
  assert_eq!(offset_error.offset(), 17usize);

  let positioned = Error::with_position(ErrorKind::InvalidUtf8, 9usize, 2usize, 4usize);
  assert(positioned.kind() == ErrorKind::InvalidUtf8);
  assert_eq!(positioned.offset(), 9usize);
  match positioned.line() {
    Option::Some(value) => assert_eq!(value, 2usize),
    Option::None => panic("the positioned error must carry a line"),
  }
  match positioned.column() {
    Option::Some(value) => assert_eq!(value, 4usize),
    Option::None => panic("the positioned error must carry a column"),
  }
}

@test
func error_message_and_context_own_their_text() {
  let source = match String::from_str("bad token") {
    Result::Ok(text) => text,
    Result::Err(_) => panic("the test message must be allocatable"),
  };
  let with_message = Error::with_message(ErrorKind::Syntax, source.as_str());
  assert(with_message.kind() == ErrorKind::Syntax);
  match with_message.message() {
    Option::Some(text) => assert_eq!(text, "bad token"),
    Option::None => panic("the error must own its message"),
  }
  match with_message.path() {
    Option::Some(_) => panic("a message-only error has no path"),
    Option::None => {}
  }

  let empty_message = Error::with_message(ErrorKind::Syntax, "");
  match empty_message.message() {
    Option::Some(_) => panic("an empty message must be absent"),
    Option::None => {}
  }

  let detailed = Error::with_context(
    ErrorKind::MissingField,
    42usize,
    Option::Some(3usize),
    Option::Some(7usize),
    Option::Some(".user.name"),
    Option::Some("missing field `name`"),
  );
  assert(detailed.kind() == ErrorKind::MissingField);
  assert_eq!(detailed.offset(), 42usize);
  match detailed.line() {
    Option::Some(value) => assert_eq!(value, 3usize),
    Option::None => panic("the detailed error must carry a line"),
  }
  match detailed.column() {
    Option::Some(value) => assert_eq!(value, 7usize),
    Option::None => panic("the detailed error must carry a column"),
  }
  match detailed.path() {
    Option::Some(text) => assert_eq!(text, ".user.name"),
    Option::None => panic("the detailed error must carry a path"),
  }
  match detailed.message() {
    Option::Some(text) => assert_eq!(text, "missing field `name`"),
    Option::None => panic("the detailed error must carry a message"),
  }
}

@test
func empty_context_parts_are_treated_as_absent() {
  let empty_path = Error::with_context(
    ErrorKind::Custom,
    1usize,
    Option::None,
    Option::None,
    Option::Some(""),
    Option::Some(""),
  );
  match empty_path.path() {
    Option::Some(_) => panic("an empty path must be absent"),
    Option::None => {}
  }
  match empty_path.message() {
    Option::Some(_) => panic("an empty message must be absent"),
    Option::None => {}
  }
  match empty_path.line() {
    Option::Some(_) => panic("no line was supplied"),
    Option::None => {}
  }
  match empty_path.column() {
    Option::Some(_) => panic("no column was supplied"),
    Option::None => {}
  }
  assert_eq!(format!("{}", empty_path).as_str(), "Custom at byte 1");
}

@test
func error_human_formatting_is_stable() {
  assert_eq!(
    format!("{}", Error::new(ErrorKind::Syntax)).as_str(),
    "Syntax at byte 0",
  );
  assert_eq!(
    format!("{}", Error::at(ErrorKind::MissingField, 12usize)).as_str(),
    "MissingField at byte 12",
  );
  assert_eq!(
    format!(
      "{}",
      Error::with_message(ErrorKind::TypeMismatch, "expected bool"),
    )
    .as_str(),
    "TypeMismatch: expected bool at byte 0",
  );
  assert_eq!(
    format!(
      "{}",
      Error::with_position(ErrorKind::Syntax, 7usize, 2usize, 3usize),
    )
    .as_str(),
    "Syntax at byte 7 (line 2, column 3)",
  );

  let line_only = Error::with_context(
    ErrorKind::Syntax,
    5usize,
    Option::Some(4usize),
    Option::None,
    Option::None,
    Option::None,
  );
  assert_eq!(
    format!("{}", line_only).as_str(),
    "Syntax at byte 5 (line 4)",
  );

  let column_only = Error::with_context(
    ErrorKind::Syntax,
    5usize,
    Option::None,
    Option::Some(8usize),
    Option::None,
    Option::None,
  );
  assert_eq!(
    format!("{}", column_only).as_str(),
    "Syntax at byte 5 (column 8)",
  );

  let detailed = Error::with_context(
    ErrorKind::MissingField,
    42usize,
    Option::Some(3usize),
    Option::Some(7usize),
    Option::Some(".user.name"),
    Option::Some("missing field `name`"),
  );
  assert_eq!(
    format!("{}", detailed).as_str(),
    "MissingField: missing field `name` at byte 42 (line 3, column 7) at .user.name",
  );
}

@test
func error_developer_formatting_is_stable() {
  assert_eq!(
    format!("{:?}", Error::new(ErrorKind::Syntax)).as_str(),
    "Error { kind: Syntax, offset: 0, line: None, column: None, path: None, message: None }",
  );
  let detailed = Error::with_context(
    ErrorKind::MissingField,
    42usize,
    Option::Some(3usize),
    Option::Some(7usize),
    Option::Some(".user.name"),
    Option::Some("missing field `name`"),
  );
  assert_eq!(
    format!("{:?}", detailed).as_str(),
    "Error { kind: MissingField, offset: 42, line: Some(3), column: Some(7), path: Some(\".user.name\"), message: Some(\"missing field `name`\") }",
  );
}

@test
func limits_defaults_and_custom_values() {
  let defaults = Limits::new();
  let trait_default = Limits::default();
  assert(defaults == trait_default);
  assert_eq!(defaults.max_depth, DEFAULT_MAX_DEPTH);
  assert_eq!(defaults.max_collection, DEFAULT_MAX_COLLECTION);
  assert_eq!(defaults.max_string_bytes, DEFAULT_MAX_STRING_BYTES);
  assert_eq!(defaults.max_number_bytes, DEFAULT_MAX_NUMBER_BYTES);
  assert_eq!(defaults.max_depth, 128usize);
  assert_eq!(defaults.max_collection, 1_048_576usize);
  assert_eq!(defaults.max_string_bytes, 67_108_864usize);
  assert_eq!(defaults.max_number_bytes, 4_096usize);

  let copied = defaults;
  let cloned = defaults.clone();
  assert(copied == cloned);
  assert(copied == Limits::new());

  let custom = Limits {
    max_depth: 0usize,
    max_collection: 0usize,
    max_string_bytes: 0usize,
    max_number_bytes: 0usize,
  };
  assert_eq!(custom.max_depth, 0usize);
  assert_eq!(custom.max_collection, 0usize);
  assert_eq!(custom.max_string_bytes, 0usize);
  assert_eq!(custom.max_number_bytes, 0usize);
  assert(custom != Limits::default());
}
