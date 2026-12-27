// Integration tests for the dynamic JSON value model, its strict parser,
// number categories, deterministic object output, limits, equality, and binary
// round-trips. They use only the public package API through the consumer alias.

use seal_serialize::Error;
use seal_serialize::ErrorKind;
use seal_serialize::Limits;
use seal_serialize::binary;
use seal_serialize::json;
use seal_serialize::json::Number;
use seal_serialize::json::Value;
use std::option::Option;
use std::result::Result;
use std::string::String;
use std::vec::Vec;

func error_text(error: *Error) -> String {
  format!("error: {}", error)
}

func parse_value(text: *str) -> Value {
  match json::parse(text) {
    Result::Ok(value) => value,
    Result::Err(error) => {
      let message = error_text(&error);
      panic(message.as_str())
    }
  }
}

func expect_parse_error(text: *str) -> Error {
  match json::parse(text) {
    Result::Ok(_) => panic("expected a parse error"),
    Result::Err(error) => error,
  }
}

func expect_parse_error_with(text: *str, limits: Limits) -> Error {
  match json::parse_with(text, limits) {
    Result::Ok(_) => panic("expected a parse error"),
    Result::Err(error) => error,
  }
}

func parse_slice_value(bytes: *[u8]) -> Value {
  match json::parse_slice(bytes) {
    Result::Ok(value) => value,
    Result::Err(error) => {
      let message = error_text(&error);
      panic(message.as_str())
    }
  }
}

func expect_parse_slice_error(bytes: *[u8]) -> Error {
  match json::parse_slice(bytes) {
    Result::Ok(_) => panic("expected a parse error"),
    Result::Err(error) => error,
  }
}

func expect_parse_slice_error_with(bytes: *[u8], limits: Limits) -> Error {
  match json::parse_slice_with(bytes, limits) {
    Result::Ok(_) => panic("expected a parse error"),
    Result::Err(error) => error,
  }
}

func encode_value(value: *Value) -> String {
  match json::to_string(value) {
    Result::Ok(text) => text,
    Result::Err(error) => {
      let message = error_text(&error);
      panic(message.as_str())
    }
  }
}

func expect_value_encode_error(value: *Value) -> Error {
  match json::to_string(value) {
    Result::Ok(_) => panic("expected an encode error"),
    Result::Err(error) => error,
  }
}

func expect_value_encode_error_with(value: *Value, limits: Limits) -> Error {
  match json::to_string_with(value, limits) {
    Result::Ok(_) => panic("expected an encode error"),
    Result::Err(error) => error,
  }
}

func binary_encode_value(value: *Value) -> Vec<u8> {
  match binary::to_bytes(value) {
    Result::Ok(bytes) => bytes,
    Result::Err(error) => {
      let message = error_text(&error);
      panic(message.as_str())
    }
  }
}

func binary_decode_value(bytes: *[u8]) -> Value {
  match binary::from_bytes::<Value>(bytes) {
    Result::Ok(value) => value,
    Result::Err(error) => {
      let message = error_text(&error);
      panic(message.as_str())
    }
  }
}

func expect_binary_decode_error(bytes: *[u8]) -> Error {
  match binary::from_bytes::<Value>(bytes) {
    Result::Ok(_) => panic("expected a binary decode error"),
    Result::Err(error) => error,
  }
}

func expect_binary_decode_error_with(bytes: *[u8], limits: Limits) -> Error {
  match binary::from_bytes_with::<Value>(bytes, limits) {
    Result::Ok(_) => panic("expected a binary decode error"),
    Result::Err(error) => error,
  }
}

func expect_binary_encode_error_with(value: *Value, limits: Limits) -> Error {
  match binary::to_bytes_with(value, limits) {
    Result::Ok(_) => panic("expected a binary encode error"),
    Result::Err(error) => error,
  }
}

func assert_path(error: *Error, expected: *str) {
  match error.path() {
    Option::Some(path) => assert_eq!(path, expected),
    Option::None => panic("the error must carry a path"),
  }
}

func assert_message(error: *Error, expected: *str) {
  match error.message() {
    Option::Some(text) => assert_eq!(text, expected),
    Option::None => panic("the error must carry a message"),
  }
}

func assert_str(value: *Value, expected: *str) {
  match value.as_str() {
    Option::Some(text) => assert_eq!(text, expected),
    Option::None => panic("expected a string value"),
  }
}

func assert_float_bits(value: *Value, expected: u64) {
  match value.as_number() {
    Option::Some(Number::Float(actual)) => assert_eq!(actual.to_bits(), expected),
    _ => panic("expected a float value"),
  }
}

func text_value(value: *str) -> String {
  match String::from_str(value) {
    Result::Ok(text) => text,
    Result::Err(_) => panic("string allocation failed"),
  }
}

func custom_limits(
  max_depth: usize,
  max_collection: usize,
  max_string_bytes: usize,
  max_number_bytes: usize,
) -> Limits {
  Limits {
    max_depth: max_depth,
    max_collection: max_collection,
    max_string_bytes: max_string_bytes,
    max_number_bytes: max_number_bytes,
  }
}

@test
func value_parses_scalars_and_accessors() {
  let null_value = parse_value(" null ");
  assert(null_value.is_null());
  assert(!null_value.is_bool());
  assert(!null_value.is_number());
  assert(!null_value.is_string());
  assert(!null_value.is_array());
  assert(!null_value.is_object());
  assert(null_value == Value::Null);

  let true_value = parse_value("true");
  assert(true_value.is_bool());
  assert(true_value == Value::Bool(true));
  match true_value.as_bool() {
    Option::Some(value) => assert(value),
    Option::None => panic("expected a boolean value"),
  }
  let false_value = parse_value("false");
  assert(false_value == Value::Bool(false));
  match false_value.as_bool() {
    Option::Some(value) => assert(!value),
    Option::None => panic("expected a boolean value"),
  }
  match true_value.as_bool() {
    Option::Some(value) => assert(value),
    Option::None => panic("expected a boolean value"),
  }
  match true_value.as_number() {
    Option::Some(_) => panic("a boolean is not a number"),
    Option::None => {}
  }
  match true_value.as_str() {
    Option::Some(_) => panic("a boolean is not a string"),
    Option::None => {}
  }

  let string_value = parse_value("\"a\\n\\u00e9\\uD83D\\uDE00\"");
  assert(string_value.is_string());
  assert_str(&string_value, "a\né😀");
  let expected_text = text_value("a\né😀");
  assert(string_value == Value::String(expected_text));
  match string_value.as_string() {
    Option::Some(text) => assert_eq!(text.as_str(), "a\né😀"),
    Option::None => panic("expected string storage"),
  }

  let number_value = parse_value("42");
  assert(number_value.is_number());
  assert(number_value == Value::Number(Number::Integer(42i64)));
  match number_value.as_bool() {
    Option::Some(_) => panic("a number is not a boolean"),
    Option::None => {}
  }
  match number_value.as_str() {
    Option::Some(_) => panic("a number is not a string"),
    Option::None => {}
  }
}

@test
func value_numbers_preserve_categories_and_boundaries() {
  let zero = parse_value("0");
  assert(zero == Value::Number(Number::Integer(0i64)));
  match zero.as_number() {
    Option::Some(Number::Integer(value)) => assert_eq!(value, 0i64),
    _ => panic("zero must be a signed integer"),
  }

  let negative = parse_value("-1");
  assert(negative == Value::Number(Number::Integer(-1i64)));
  let min_signed = parse_value("-9223372036854775808");
  assert(min_signed == Value::Number(Number::Integer(i64::MIN)));
  let max_signed = parse_value("9223372036854775807");
  assert(max_signed == Value::Number(Number::Integer(i64::MAX)));

  let first_unsigned = parse_value("9223372036854775808");
  assert(first_unsigned == Value::Number(Number::Unsigned(9223372036854775808u64)));
  match first_unsigned.as_number() {
    Option::Some(Number::Unsigned(value)) => assert_eq!(value, 9223372036854775808u64),
    _ => panic("values above i64::MAX must be unsigned"),
  }
  match first_unsigned.as_i64() {
    Option::Some(_) => panic("an unsigned value above i64::MAX must not narrow"),
    Option::None => {}
  }
  match first_unsigned.as_u64() {
    Option::Some(value) => assert_eq!(value, 9223372036854775808u64),
    Option::None => panic("expected an unsigned accessor value"),
  }

  let max_unsigned = parse_value("18446744073709551615");
  assert(max_unsigned == Value::Number(Number::Unsigned(u64::MAX)));
  assert_eq!(
    encode_value(&max_unsigned).as_str(),
    "18446744073709551615",
  );

  let overflow_unsigned = expect_parse_error("18446744073709551616");
  assert(overflow_unsigned.kind() == ErrorKind::NumberOutOfRange);
  assert_eq!(overflow_unsigned.offset(), 0usize);
  assert_message(&overflow_unsigned, "integer out of range");

  let overflow_signed = expect_parse_error("-9223372036854775809");
  assert(overflow_signed.kind() == ErrorKind::NumberOutOfRange);
  assert_eq!(overflow_signed.offset(), 0usize);

  let fractional = parse_value("1.5");
  assert(fractional == Value::Number(Number::Float(1.5f64)));
  match fractional.as_number() {
    Option::Some(Number::Float(value)) => assert_eq!(value.to_bits(), 1.5f64.to_bits()),
    _ => panic("fractional syntax must produce a float"),
  }
  match fractional.as_i64() {
    Option::Some(_) => panic("a float must not narrow to an integer"),
    Option::None => {}
  }
  match fractional.as_u64() {
    Option::Some(_) => panic("a float must not narrow to an unsigned integer"),
    Option::None => {}
  }

  let exponent = parse_value("1e2");
  assert(exponent == Value::Number(Number::Float(100.0f64)));
  let integral_float = parse_value("1.0");
  match integral_float.as_number() {
    Option::Some(Number::Float(value)) => assert_eq!(value.to_bits(), 1.0f64.to_bits()),
    _ => panic("fraction syntax must keep the float category"),
  }

  let inf = expect_parse_error("1e400");
  assert(inf.kind() == ErrorKind::NumberOutOfRange);
  let negative_inf = expect_parse_error("-1e400");
  assert(negative_inf.kind() == ErrorKind::NumberOutOfRange);

  let positive_underflow = parse_value("1e-400");
  assert_float_bits(&positive_underflow, 0u64);
  let negative_underflow = parse_value("-1e-400");
  assert_float_bits(&negative_underflow, 0x8000000000000000u64);

  let negative_zero = parse_value("-0.0");
  assert_float_bits(&negative_zero, 0x8000000000000000u64);
  assert_eq!(encode_value(&negative_zero).as_str(), "-0.0");
  let negative_zero_back = parse_value("-0.0");
  assert_float_bits(&negative_zero_back, 0x8000000000000000u64);
  let encoded_negative_zero = encode_value(&negative_zero);
  let parsed_negative_zero = parse_value(encoded_negative_zero.as_str());
  assert_float_bits(&parsed_negative_zero, 0x8000000000000000u64);

  let integer_negative_zero = parse_value("-0");
  assert(integer_negative_zero == Value::Number(Number::Integer(0i64)));

  let unsigned_small = Number::Unsigned(42u64);
  match unsigned_small.as_i64() {
    Option::Some(value) => assert_eq!(value, 42i64),
    Option::None => panic("small unsigned values fit i64"),
  }
  let negative_integer = Number::Integer(-1i64);
  match negative_integer.as_u64() {
    Option::Some(_) => panic("negative integers do not fit u64"),
    Option::None => {}
  }
  let float_number = Number::Float(-0.0f64);
  match float_number.as_i64() {
    Option::Some(_) => panic("floats are not integers"),
    Option::None => {}
  }
  match float_number.as_f64() {
    Option::Some(value) => assert_eq!(value.to_bits(), 0x8000000000000000u64),
    Option::None => panic("float accessor must succeed"),
  }
}

@test
func value_objects_are_sorted_and_roundtrip() {
  let value = parse_value(
    "{\"b\":2,\"a\":{\"z\":true,\"y\":null},\"a2\":[3,2,1]}",
  );
  assert(value.is_object());
  assert_eq!(
    encode_value(&value).as_str(),
    "{\"a\":{\"y\":null,\"z\":true},\"a2\":[3,2,1],\"b\":2}",
  );
  let sorted = parse_value(
    "{\"a\":{\"y\":null,\"z\":true},\"a2\":[3,2,1],\"b\":2}",
  );
  assert(value == sorted);

  match value.get("b") {
    Option::Some(member) => match member.as_i64() {
      Option::Some(number) => assert_eq!(number, 2i64),
      Option::None => panic("expected an integer member"),
    },
    Option::None => panic("missing object member"),
  }
  match value.get("missing") {
    Option::Some(_) => panic("a missing key must not resolve"),
    Option::None => {}
  }
  match value.get_index(0usize) {
    Option::Some(_) => panic("an object is not an array"),
    Option::None => {}
  }

  let object = match value.as_object() {
    Option::Some(object) => object,
    Option::None => panic("expected object storage"),
  };
  let mut cursor = (*object).iter();
  let first = cursor.next();
  assert_eq!((*first.0).as_str(), "a");
  let second = cursor.next();
  assert_eq!((*second.0).as_str(), "a2");
  let third = cursor.next();
  assert_eq!((*third.0).as_str(), "b");
  assert(!cursor.has_next());

  match value.get("a2") {
    Option::Some(array_value) => {
      match array_value.get_index(1usize) {
        Option::Some(element) => match element.as_i64() {
          Option::Some(number) => assert_eq!(number, 2i64),
          Option::None => panic("expected an integer element"),
        },
        Option::None => panic("missing array element"),
      }
      match array_value.get_index(3usize) {
        Option::Some(_) => panic("an out-of-range index must not resolve"),
        Option::None => {}
      }
      match array_value.get("a") {
        Option::Some(_) => panic("an array is not an object"),
        Option::None => {}
      }
    }
    Option::None => panic("missing array member"),
  }

  let reparsed = parse_value(encode_value(&value).as_str());
  assert(reparsed == value);

  let mut mutable_array = parse_value("[1,2]");
  match mutable_array.as_array_mut() {
    Option::Some(values) => match (*values).try_push(Value::Number(Number::Integer(3i64))) {
      Result::Ok(()) => {}
      Result::Err(_) => panic("push must succeed"),
    },
    Option::None => panic("expected mutable array storage"),
  }
  assert_eq!(encode_value(&mutable_array).as_str(), "[1,2,3]");

  let mut mutable_object = parse_value("{\"a\":1}");
  match mutable_object.as_object_mut() {
    Option::Some(object_mut) => {
      let key = text_value("b");
      let _ = (*object_mut).insert(key, Value::Null);
    }
    Option::None => panic("expected mutable object storage"),
  }
  assert_eq!(encode_value(&mutable_object).as_str(), "{\"a\":1,\"b\":null}");
}

@test
func value_equality_is_structural_and_category_aware() {
  assert(parse_value("{\"a\":[1,true,null],\"b\":\"x\"}")
    == parse_value("{\"b\":\"x\",\"a\":[1,true,null]}"));
  assert(parse_value("[1,2]") != parse_value("[1,3]"));
  assert(parse_value("[1,2]") != parse_value("[1,2,3]"));
  assert(parse_value("{\"a\":1}") != parse_value("{\"a\":1,\"b\":2}"));
  assert(parse_value("{\"a\":1}") != parse_value("{\"b\":1}"));

  let integer_one = Value::Number(Number::Integer(1i64));
  let unsigned_one = Value::Number(Number::Unsigned(1u64));
  let float_one = Value::Number(Number::Float(1.0f64));
  assert(integer_one != unsigned_one);
  assert(unsigned_one != float_one);
  assert(integer_one != float_one);
  assert(Value::Bool(true) != Value::Number(Number::Integer(1i64)));
  assert(Value::String(text_value("1")) != integer_one);

  let negative_zero = Value::Number(Number::Float(f64::from_bits(0x8000000000000000u64)));
  let positive_zero = Value::Number(Number::Float(0.0f64));
  assert(negative_zero == positive_zero);
  assert_float_bits(&negative_zero, 0x8000000000000000u64);
  assert_float_bits(&positive_zero, 0u64);

  let nan_bits = 0x7ff8000000000000u64;
  let nan_value = Value::Number(Number::Float(f64::from_bits(nan_bits)));
  assert(nan_value != nan_value);
}

@test
func value_parse_rejects_duplicate_object_keys_and_reports_path() {
  let duplicate = expect_parse_error("{\"a\":1,\"a\":2}");
  assert(duplicate.kind() == ErrorKind::DuplicateKey);
  assert_path(&duplicate, "[1].key");
  assert_message(&duplicate, "duplicate map key");

  let escaped_duplicate = expect_parse_error("{\"a\":1,\"\\u0061\":2}");
  assert(escaped_duplicate.kind() == ErrorKind::DuplicateKey);
  assert_path(&escaped_duplicate, "[1].key");

  let nested = expect_parse_error("{\"outer\":{\"x\":1,\"x\":2}}");
  assert(nested.kind() == ErrorKind::DuplicateKey);
  assert_path(&nested, "[0].value[1].key");

  let array_entry = expect_parse_error("[{\"a\":1,\"b\":2,\"a\":3}]");
  assert(array_entry.kind() == ErrorKind::DuplicateKey);
  assert_path(&array_entry, "[0][2].key");
}

@test
func value_parse_rejects_invalid_text_errors() {
  let empty = expect_parse_error("");
  assert(empty.kind() == ErrorKind::UnexpectedEnd);
  assert_eq!(empty.offset(), 0usize);
  let whitespace = expect_parse_error(" \n");
  assert(whitespace.kind() == ErrorKind::UnexpectedEnd);
  assert_eq!(whitespace.offset(), 2usize);

  let trailing = expect_parse_error("1 2");
  assert(trailing.kind() == ErrorKind::TrailingData);
  assert_eq!(trailing.offset(), 2usize);

  let bom = expect_parse_error("\u{FEFF}{}");
  assert(bom.kind() == ErrorKind::Syntax);
  assert_eq!(bom.offset(), 0usize);
  assert_message(&bom, "byte order mark is not allowed in JSON");

  let line_comment = expect_parse_error("// comment\n1");
  assert(line_comment.kind() == ErrorKind::Syntax);
  assert_eq!(line_comment.offset(), 0usize);
  let block_comment = expect_parse_error("/*x*/1");
  assert(block_comment.kind() == ErrorKind::Syntax);
  assert_eq!(block_comment.offset(), 0usize);
  let trailing_comment = expect_parse_error("1 // comment");
  assert(trailing_comment.kind() == ErrorKind::TrailingData);
  assert_eq!(trailing_comment.offset(), 2usize);

  let trailing_array_comma = expect_parse_error("[1,]");
  assert(trailing_array_comma.kind() == ErrorKind::Syntax);
  let trailing_object_comma = expect_parse_error("{\"a\":1,}");
  assert(trailing_object_comma.kind() == ErrorKind::Syntax);
  let missing_colon = expect_parse_error("{\"a\" 1}");
  assert(missing_colon.kind() == ErrorKind::Syntax);
  let missing_comma = expect_parse_error("[1 2]");
  assert(missing_comma.kind() == ErrorKind::Syntax);

  let lone_high = expect_parse_error("\"\\uD800\"");
  assert(lone_high.kind() == ErrorKind::InvalidChar);
  let lone_low = expect_parse_error("\"\\uDC00\"");
  assert(lone_low.kind() == ErrorKind::InvalidChar);
  let bad_escape = expect_parse_error("\"\\x\"");
  assert(bad_escape.kind() == ErrorKind::Syntax);
  let bad_hex = expect_parse_error("\"\\u12xz\"");
  assert(bad_hex.kind() == ErrorKind::Syntax);
  let control = expect_parse_error("\"a\nb\"");
  assert(control.kind() == ErrorKind::Syntax);
  assert_eq!(control.offset(), 2usize);
  let unterminated = expect_parse_error("\"abc");
  assert(unterminated.kind() == ErrorKind::UnexpectedEnd);

  let leading_zero = expect_parse_error("01");
  assert(leading_zero.kind() == ErrorKind::InvalidNumber);
  assert_eq!(leading_zero.offset(), 1usize);
  let negative_leading_zero = expect_parse_error("-01");
  assert(negative_leading_zero.kind() == ErrorKind::InvalidNumber);
  let plus = expect_parse_error("+1");
  assert(plus.kind() == ErrorKind::InvalidNumber);
  let leading_dot = expect_parse_error(".5");
  assert(leading_dot.kind() == ErrorKind::InvalidNumber);
  let trailing_dot = expect_parse_error("1.");
  assert(trailing_dot.kind() == ErrorKind::InvalidNumber);
  let exponent_missing = expect_parse_error("1e");
  assert(exponent_missing.kind() == ErrorKind::InvalidNumber);
  let exponent_sign_missing = expect_parse_error("1e+");
  assert(exponent_sign_missing.kind() == ErrorKind::InvalidNumber);
  let dash = expect_parse_error("-");
  assert(dash.kind() == ErrorKind::InvalidNumber);
  let nan = expect_parse_error("NaN");
  assert(nan.kind() == ErrorKind::InvalidNumber);
  let infinity = expect_parse_error("Infinity");
  assert(infinity.kind() == ErrorKind::InvalidNumber);
  let short_true = expect_parse_error("tru");
  assert(short_true.kind() == ErrorKind::UnexpectedEnd);
  let bad_true = expect_parse_error("trux");
  assert(bad_true.kind() == ErrorKind::Syntax);
  assert_eq!(bad_true.offset(), 3usize);

  let vertical_tab = expect_parse_error("\u{000B}1");
  assert(vertical_tab.kind() == ErrorKind::Syntax);
  assert_eq!(vertical_tab.offset(), 0usize);
  let trailing_vertical_tab = expect_parse_error("1\u{000B}");
  assert(trailing_vertical_tab.kind() == ErrorKind::Syntax);
  assert_eq!(trailing_vertical_tab.offset(), 1usize);
  let non_breaking_space = expect_parse_error("\u{00A0}1");
  assert(non_breaking_space.kind() == ErrorKind::Syntax);
  assert_eq!(non_breaking_space.offset(), 0usize);
}

@test
func value_parse_slices_and_utf8_errors() {
  let valid: [u8; 5] = [32u8, 34u8, 65u8, 34u8, 32u8];
  let value = parse_slice_value(&valid);
  assert(value == Value::String(text_value("A")));
  assert(parse_slice_value(&valid) == parse_value(" \"A\" "));

  let invalid: [u8; 3] = [34u8, 0xffu8, 34u8];
  let error = expect_parse_slice_error(&invalid);
  assert(error.kind() == ErrorKind::InvalidUtf8);
  assert_eq!(error.offset(), 1usize);
  match error.line() {
    Option::Some(value) => assert_eq!(value, 1usize),
    Option::None => panic("an invalid UTF-8 error must carry a line"),
  }
  match error.column() {
    Option::Some(value) => assert_eq!(value, 2usize),
    Option::None => panic("an invalid UTF-8 error must carry a column"),
  }
  assert_message(&error, "input is not valid UTF-8");

  let valid_utf8_text = text_value("{\"é\":\"😀\"}");
  let parsed = parse_slice_value(valid_utf8_text.as_bytes());
  match parsed.get("é") {
    Option::Some(member) => assert_str(member, "😀"),
    Option::None => panic("missing unicode member"),
  }
}

@test
func value_limits_apply_to_parse_and_encode() {
  let depth_zero = custom_limits(0usize, 8usize, 64usize, 64usize);
  let scalar_ok = match json::parse_with("1", depth_zero) {
    Result::Ok(value) => value,
    Result::Err(_) => panic("a scalar must fit max_depth zero"),
  };
  assert(scalar_ok == Value::Number(Number::Integer(1i64)));
  let empty_string_ok = match json::parse_with("\"\"", depth_zero) {
    Result::Ok(value) => value,
    Result::Err(_) => panic("an empty string must fit max_depth zero"),
  };
  assert(empty_string_ok == Value::String(text_value("")));
  let scalar_depth_error = expect_parse_error_with("[]", depth_zero);
  assert(scalar_depth_error.kind() == ErrorKind::DepthLimit);
  let object_depth_error = expect_parse_error_with("{}", depth_zero);
  assert(object_depth_error.kind() == ErrorKind::DepthLimit);

  let depth_one = custom_limits(1usize, 8usize, 64usize, 64usize);
  let flat = match json::parse_with("[1]", depth_one) {
    Result::Ok(value) => value,
    Result::Err(_) => panic("one container level must fit max_depth one"),
  };
  assert(flat == parse_value("[1]"));
  let nested_depth_error = expect_parse_error_with("[[1]]", depth_one);
  assert(nested_depth_error.kind() == ErrorKind::DepthLimit);

  let collection_one = custom_limits(8usize, 1usize, 64usize, 64usize);
  let one_element = match json::parse_with("[1]", collection_one) {
    Result::Ok(value) => value,
    Result::Err(_) => panic("one element must fit max_collection one"),
  };
  assert(one_element == parse_value("[1]"));
  let array_limit = expect_parse_error_with("[1,2]", collection_one);
  assert(array_limit.kind() == ErrorKind::LengthLimit);
  let object_limit = expect_parse_error_with("{\"a\":1,\"b\":2}", collection_one);
  assert(object_limit.kind() == ErrorKind::LengthLimit);

  let collection_zero = custom_limits(8usize, 0usize, 64usize, 64usize);
  let empty_array = match json::parse_with("[]", collection_zero) {
    Result::Ok(value) => value,
    Result::Err(_) => panic("an empty array must fit max_collection zero"),
  };
  assert(empty_array == Value::Array(Vec::<Value>::new()));
  let empty_object = match json::parse_with("{}", collection_zero) {
    Result::Ok(value) => value,
    Result::Err(_) => panic("an empty object must fit max_collection zero"),
  };
  assert(empty_object.is_object());
  let non_empty_array = expect_parse_error_with("[1]", collection_zero);
  assert(non_empty_array.kind() == ErrorKind::LengthLimit);
  let non_empty_object = expect_parse_error_with("{\"a\":1}", collection_zero);
  assert(non_empty_object.kind() == ErrorKind::LengthLimit);

  let string_one = custom_limits(8usize, 8usize, 1usize, 64usize);
  let string_two = custom_limits(8usize, 8usize, 2usize, 64usize);
  let string_ok = match json::parse_with("\"ab\"", string_two) {
    Result::Ok(value) => value,
    Result::Err(_) => panic("two UTF-8 bytes must fit max_string_bytes two"),
  };
  assert_str(&string_ok, "ab");
  let string_error = expect_parse_error_with("\"abc\"", string_two);
  assert(string_error.kind() == ErrorKind::LengthLimit);
  let unicode_ok = match json::parse_with("\"é\"", string_two) {
    Result::Ok(value) => value,
    Result::Err(_) => panic("a two-byte scalar must fit max_string_bytes two"),
  };
  assert_str(&unicode_ok, "é");
  let unicode_error = expect_parse_error_with("\"éa\"", string_two);
  assert(unicode_error.kind() == ErrorKind::LengthLimit);
  let key_ok = match json::parse_with("{\"ab\":1}", string_two) {
    Result::Ok(value) => value,
    Result::Err(_) => panic("a two-byte key must fit max_string_bytes two"),
  };
  assert(key_ok.is_object());
  let key_error = expect_parse_error_with("{\"abc\":1}", string_two);
  assert(key_error.kind() == ErrorKind::LengthLimit);

  let string_zero = custom_limits(8usize, 8usize, 0usize, 64usize);
  let empty_string = match json::parse_with("\"\"", string_zero) {
    Result::Ok(value) => value,
    Result::Err(_) => panic("an empty string must fit max_string_bytes zero"),
  };
  assert(empty_string == Value::String(text_value("")));
  let non_empty_string = expect_parse_error_with("\"a\"", string_zero);
  assert(non_empty_string.kind() == ErrorKind::LengthLimit);

  let number_three = custom_limits(8usize, 8usize, 64usize, 3usize);
  let integer_ok = match json::parse_with("123", number_three) {
    Result::Ok(value) => value,
    Result::Err(_) => panic("a three-byte number must fit max_number_bytes three"),
  };
  assert(integer_ok == Value::Number(Number::Integer(123i64)));
  let float_ok = match json::parse_with("1.5", number_three) {
    Result::Ok(value) => value,
    Result::Err(_) => panic("a three-byte float must fit max_number_bytes three"),
  };
  assert(float_ok == Value::Number(Number::Float(1.5f64)));
  let integer_limit = expect_parse_error_with("1234", number_three);
  assert(integer_limit.kind() == ErrorKind::LengthLimit);
  assert_eq!(integer_limit.offset(), 0usize);
  let signed_limit = expect_parse_error_with("-1.5", number_three);
  assert(signed_limit.kind() == ErrorKind::LengthLimit);
  assert_eq!(signed_limit.offset(), 0usize);
  let negative_zero_limit = expect_parse_error_with("-0.0", number_three);
  assert(negative_zero_limit.kind() == ErrorKind::LengthLimit);
  let negative_zero_ok = match json::parse_with("-0.0", custom_limits(8usize, 8usize, 64usize, 4usize)) {
    Result::Ok(value) => value,
    Result::Err(_) => panic("four bytes must fit max_number_bytes four"),
  };
  assert_float_bits(&negative_zero_ok, 0x8000000000000000u64);

  let text_bytes = text_value("[1,2]");
  let slice_limit = expect_parse_slice_error_with(
    text_bytes.as_bytes(),
    collection_one,
  );
  assert(slice_limit.kind() == ErrorKind::LengthLimit);

  let encoded_object = parse_value("{\"a\":1,\"b\":2}");
  let encode_collection_limit =
    expect_value_encode_error_with(&encoded_object, collection_one);
  assert(encode_collection_limit.kind() == ErrorKind::LengthLimit);
  let encoded_string = Value::String(text_value("abc"));
  let encode_string_limit = expect_value_encode_error_with(&encoded_string, string_two);
  assert(encode_string_limit.kind() == ErrorKind::LengthLimit);
  let encoded_integer = Value::Number(Number::Integer(1234i64));
  let encode_number_limit = expect_value_encode_error_with(&encoded_integer, number_three);
  assert(encode_number_limit.kind() == ErrorKind::LengthLimit);

  let number_zero = custom_limits(8usize, 8usize, 64usize, 0usize);
  let binary_bytes = match binary::to_bytes_with(&encoded_integer, number_zero) {
    Result::Ok(bytes) => bytes,
    Result::Err(_) => panic("binary numbers must ignore max_number_bytes"),
  };
  let binary_back = match binary::from_bytes_with::<Value>(
    binary_bytes.as_slice(),
    number_zero,
  ) {
    Result::Ok(value) => value,
    Result::Err(_) => panic("binary Value decode must ignore max_number_bytes"),
  };
  assert(binary_back == encoded_integer);

  let scalar_value = Value::Number(Number::Integer(1i64));
  let scalar_bytes = match binary::to_bytes_with(&scalar_value, depth_zero) {
    Result::Ok(bytes) => bytes,
    Result::Err(_) => panic("a binary scalar must fit max_depth zero"),
  };
  let scalar_back = match binary::from_bytes_with::<Value>(
    scalar_bytes.as_slice(),
    depth_zero,
  ) {
    Result::Ok(value) => value,
    Result::Err(_) => panic("binary scalar decode must fit max_depth zero"),
  };
  assert(scalar_back == scalar_value);

  let array_value = parse_value("[1]");
  let array_bytes = binary_encode_value(&array_value);
  let binary_depth_error = expect_binary_decode_error_with(
    array_bytes.as_slice(),
    depth_zero,
  );
  assert(binary_depth_error.kind() == ErrorKind::DepthLimit);
  let binary_collection_encode =
    expect_binary_encode_error_with(&array_value, collection_zero);
  assert(binary_collection_encode.kind() == ErrorKind::LengthLimit);
  let binary_collection_decode = expect_binary_decode_error_with(
    array_bytes.as_slice(),
    collection_zero,
  );
  assert(binary_collection_decode.kind() == ErrorKind::LengthLimit);

  let binary_string = Value::String(text_value("ab"));
  let binary_string_bytes = binary_encode_value(&binary_string);
  let binary_string_encode = expect_binary_encode_error_with(&binary_string, string_one);
  assert(binary_string_encode.kind() == ErrorKind::LengthLimit);
  let binary_string_decode = expect_binary_decode_error_with(
    binary_string_bytes.as_slice(),
    string_one,
  );
  assert(binary_string_decode.kind() == ErrorKind::LengthLimit);
}

@test
func value_binary_roundtrip_preserves_model_shape() {
  let complex = parse_value(
    "{\"a\":null,\"b\":true,\"c\":-42,\"d\":18446744073709551615,\"e\":1.5,\"f\":\"hé\\n\",\"g\":[1,\"two\",false,{\"x\":[]}],\"h\":{}}",
  );
  let bytes = binary_encode_value(&complex);
  let decoded = binary_decode_value(bytes.as_slice());
  assert(decoded == complex);
  assert_eq!(
    encode_value(&decoded).as_str(),
    "{\"a\":null,\"b\":true,\"c\":-42,\"d\":18446744073709551615,\"e\":1.5,\"f\":\"hé\\n\",\"g\":[1,\"two\",false,{\"x\":[]}],\"h\":{}}",
  );

  match decoded.get("c") {
    Option::Some(member) => match member.as_number() {
      Option::Some(Number::Integer(value)) => assert_eq!(value, -42i64),
      _ => panic("binary round-trip must keep signed integers"),
    },
    Option::None => panic("missing signed integer member"),
  }
  match decoded.get("d") {
    Option::Some(member) => match member.as_number() {
      Option::Some(Number::Unsigned(value)) => assert(value == u64::MAX),
      _ => panic("binary round-trip must keep unsigned integers"),
    },
    Option::None => panic("missing unsigned integer member"),
  }
  match decoded.get("e") {
    Option::Some(member) => match member.as_number() {
      Option::Some(Number::Float(value)) => assert_eq!(value.to_bits(), 1.5f64.to_bits()),
      _ => panic("binary round-trip must keep floats"),
    },
    Option::None => panic("missing float member"),
  }
  match decoded.get("f") {
    Option::Some(member) => assert_str(member, "hé\n"),
    Option::None => panic("missing string member"),
  }

  let negative_zero = Value::Number(Number::Float(f64::from_bits(0x8000000000000000u64)));
  let negative_zero_bytes = binary_encode_value(&negative_zero);
  let negative_zero_back = binary_decode_value(negative_zero_bytes.as_slice());
  assert_float_bits(&negative_zero_back, 0x8000000000000000u64);

  let nan_bits = 0x7ff8000000000000u64;
  let nan_value = Value::Number(Number::Float(f64::from_bits(nan_bits)));
  let nan_bytes = binary_encode_value(&nan_value);
  let nan_back = binary_decode_value(nan_bytes.as_slice());
  assert_float_bits(&nan_back, nan_bits);
  assert(expect_value_encode_error(&nan_value).kind() == ErrorKind::UnsupportedValue);

  let infinity_bits = 0x7ff0000000000000u64;
  let infinity_value = Value::Number(Number::Float(f64::from_bits(infinity_bits)));
  let infinity_bytes = binary_encode_value(&infinity_value);
  let infinity_back = binary_decode_value(infinity_bytes.as_slice());
  assert_float_bits(&infinity_back, infinity_bits);
  assert(expect_value_encode_error(&infinity_value).kind() == ErrorKind::UnsupportedValue);

  let unsorted = parse_value("{\"b\":2,\"a\":1}");
  let sorted_bytes = binary_encode_value(&unsorted);
  let sorted_back = binary_decode_value(sorted_bytes.as_slice());
  assert_eq!(encode_value(&sorted_back).as_str(), "{\"a\":1,\"b\":2}");

  let unsupported_tag: [u8; 10] = [
    0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x12u8, 0x01u8, 0x00u8, 0x00u8, 0x00u8,
  ];
  let tag_error = expect_binary_decode_error(&unsupported_tag);
  assert(tag_error.kind() == ErrorKind::TypeMismatch);
  assert_eq!(tag_error.offset(), 5usize);
  assert_message(&tag_error, "binary value tag is not supported by the value model");

  let invalid_tag: [u8; 6] = [
    0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0xFFu8,
  ];
  let invalid_tag_error = expect_binary_decode_error(&invalid_tag);
  assert(invalid_tag_error.kind() == ErrorKind::InvalidTag);
  assert_eq!(invalid_tag_error.offset(), 5usize);

  let invalid_utf8: [u8; 8] = [
    0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x23u8, 0x01u8, 0xFFu8,
  ];
  let utf8_error = expect_binary_decode_error(&invalid_utf8);
  assert(utf8_error.kind() == ErrorKind::InvalidUtf8);
  assert_eq!(utf8_error.offset(), 7usize);

  let duplicate_map: [u8; 31] = [
    0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8,
    0x25u8, 0x02u8,
    0x23u8, 0x01u8, 0x61u8,
    0x13u8, 0x01u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8,
    0x23u8, 0x01u8, 0x61u8,
    0x13u8, 0x02u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8,
  ];
  let duplicate_error = expect_binary_decode_error(&duplicate_map);
  assert(duplicate_error.kind() == ErrorKind::DuplicateKey);
  assert_path(&duplicate_error, "[1].key");
  assert_message(&duplicate_error, "duplicate map key");
}
