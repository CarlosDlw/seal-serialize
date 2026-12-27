// Integration tests for cross-format round-trips between JSON and binary,
// covering derived and built-in values, helper behavior, structured values,
// and matching error semantics.

use seal_serialize::Deserialize;
use seal_serialize::Error;
use seal_serialize::ErrorKind;
use seal_serialize::Serialize;
use seal_serialize::binary;
use seal_serialize::json;
use std::btreemap::BTreeMap;
use std::btreeset::BTreeSet;
use std::boxed::Box;
use std::hashmap::HashMap;
use std::option::Option;
use std::result::Result;
use std::string::String;
use std::vec::Vec;

@derive(Default, Serialize, Deserialize)
struct Inner {
  value: i32,
}

@derive(Default, Serialize, Deserialize)
@rename_all("snake_case")
enum Event {
  @default
  Unit,
  @rename("custom")
  @alias("old")
  Newtype(String),
  @alias("pair")
  Tuple(i32, bool),
  Named {
    @rename("full_name")
    fullName: i32,
    @alias("name")
    title: String,
    @default_value
    note: String,
  },
}

@derive(Default, Serialize, Deserialize)
@rename_all("snake_case")
struct Config {
  firstValue: i32,
  @rename("explicit")
  @alias("legacy")
  secondValue: String,
  @skip
  secret: i32,
  @skip_serializing
  @default_value
  localOnly: i32,
  @skip_deserializing
  writeOnly: bool,
  child: Inner,
  kind: Event,
}

@derive(Serialize, Deserialize)
@deny_unknown_fields
struct RoundStrict {
  required: i32,
  @default_value
  optional: i32,
}

@derive(Serialize, Deserialize)
struct GenericRecord<T>
  where T: Copy
{
  value: T,
  flag: bool,
}

func error_text(error: *Error) -> String {
  format!("error: {}", error)
}

func encode_json<T: Serialize + ?Sized>(value: *T) -> String {
  match json::to_string(value) {
    Result::Ok(text) => text,
    Result::Err(error) => {
      let message = error_text(&error);
      panic(message.as_str())
    }
  }
}

func decode_json<T: Deserialize>(text: *str) -> T {
  match json::from_str::<T>(text) {
    Result::Ok(value) => value,
    Result::Err(error) => {
      let message = error_text(&error);
      panic(message.as_str())
    }
  }
}

func encode_binary<T: Serialize + ?Sized>(value: *T) -> Vec<u8> {
  match binary::to_bytes(value) {
    Result::Ok(bytes) => bytes,
    Result::Err(error) => {
      let message = error_text(&error);
      panic(message.as_str())
    }
  }
}

func decode_binary<T: Deserialize>(bytes: *[u8]) -> T {
  match binary::from_bytes::<T>(bytes) {
    Result::Ok(value) => value,
    Result::Err(error) => {
      let message = error_text(&error);
      panic(message.as_str())
    }
  }
}

func expect_json_error<T: Deserialize>(text: *str) -> Error {
  match json::from_str::<T>(text) {
    Result::Ok(_) => panic("expected a JSON decode error"),
    Result::Err(error) => error,
  }
}

func expect_binary_error<T: Deserialize>(bytes: *[u8]) -> Error {
  match binary::from_bytes::<T>(bytes) {
    Result::Ok(_) => panic("expected a binary decode error"),
    Result::Err(error) => error,
  }
}

func assert_bytes_equal(left: *[u8], right: *[u8]) {
  assert(left.len() == right.len());
  let mut index: usize = 0;
  while index < left.len() {
    assert(left[index] == right[index]);
    index += 1usize;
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
    Option::Some(message) => assert_eq!(message, expected),
    Option::None => panic("the error must carry a message"),
  }
}

func text_value(value: *str) -> String {
  match String::from_str(value) {
    Result::Ok(text) => text,
    Result::Err(_) => panic("string allocation failed"),
  }
}

func boxed_i32(value: i32) -> Box<i32> {
  match Box::new(value) {
    Result::Ok(boxed) => boxed,
    Result::Err(_) => panic("box allocation failed"),
  }
}

func assert_cross_format_roundtrip<T: Serialize + Deserialize>(value: *T) {
  let json_text = encode_json(value);
  let binary_bytes = encode_binary(value);

  let from_json: T = decode_json(json_text.as_str());
  let json_from_json = encode_json(&from_json);
  assert_eq!(json_from_json.as_str(), json_text.as_str());
  let binary_from_json = encode_binary(&from_json);
  assert_bytes_equal(binary_from_json.as_slice(), binary_bytes.as_slice());

  let from_binary: T = decode_binary(binary_bytes.as_slice());
  let json_from_binary = encode_json(&from_binary);
  assert_eq!(json_from_binary.as_str(), json_text.as_str());
  let binary_from_binary = encode_binary(&from_binary);
  assert_bytes_equal(binary_from_binary.as_slice(), binary_bytes.as_slice());
}

func start_value() -> Vec<u8> {
  let mut bytes = Vec::<u8>::new();
  bytes.push(0x53u8);
  bytes.push(0x4Cu8);
  bytes.push(0x53u8);
  bytes.push(0x42u8);
  bytes.push(0x01u8);
  bytes
}

func push_name(out: *mut Vec<u8>, name: *str) {
  let bytes = name.as_bytes();
  let length = bytes.len();
  assert(length < 128usize);
  (*out).push(length as u8);
  (*out).extend_from_slice(bytes);
}

func push_i32(out: *mut Vec<u8>, value: i32) {
  (*out).push(0x12u8);
  let bits = value as u32;
  (*out).push((bits & 0xFFu32) as u8);
  (*out).push(((bits >> 8u32) & 0xFFu32) as u8);
  (*out).push(((bits >> 16u32) & 0xFFu32) as u8);
  (*out).push(((bits >> 24u32) & 0xFFu32) as u8);
}

func push_bool(out: *mut Vec<u8>, value: bool) {
  (*out).push(0x01u8);
  if value {
    (*out).push(1u8);
  } else {
    (*out).push(0u8);
  }
}

func push_text_payload(out: *mut Vec<u8>, text: *str) {
  (*out).push(0x23u8);
  let bytes = text.as_bytes();
  let length = bytes.len();
  assert(length < 128usize);
  (*out).push(length as u8);
  (*out).extend_from_slice(bytes);
}

func push_field_i32(out: *mut Vec<u8>, name: *str, value: i32) {
  push_name(out, name);
  push_i32(out, value);
}

func push_field_text(out: *mut Vec<u8>, name: *str, text: *str) {
  push_name(out, name);
  push_text_payload(out, text);
}

func push_field_bool(out: *mut Vec<u8>, name: *str, value: bool) {
  push_name(out, name);
  push_bool(out, value);
}

func push_variant_header(out: *mut Vec<u8>, name: *str) {
  (*out).push(0x27u8);
  push_name(out, name);
}

func config_binary() -> Vec<u8> {
  let mut bytes = start_value();
  bytes.push(0x26u8);
  bytes.push(0x07u8);
  push_field_i32(&mut bytes, "first_value", 1);
  push_field_text(&mut bytes, "legacy", "two");
  push_name(&mut bytes, "unknown");
  bytes.push(0x24u8);
  bytes.push(0x02u8);
  push_i32(&mut bytes, 1);
  bytes.push(0x26u8);
  bytes.push(0x01u8);
  push_field_i32(&mut bytes, "x", 2);
  push_field_i32(&mut bytes, "secret", 9);
  push_field_bool(&mut bytes, "write_only", true);
  push_name(&mut bytes, "child");
  bytes.push(0x26u8);
  bytes.push(0x01u8);
  push_field_i32(&mut bytes, "value", 3);
  push_name(&mut bytes, "kind");
  push_variant_header(&mut bytes, "pair");
  bytes.push(0x24u8);
  bytes.push(0x02u8);
  push_i32(&mut bytes, 4);
  push_bool(&mut bytes, true);
  bytes
}

func strict_binary(fields: *[u8], count: u8) -> Vec<u8> {
  let mut bytes = start_value();
  bytes.push(0x26u8);
  bytes.push(count);
  bytes.extend_from_slice(fields);
  bytes
}

@test
func roundtrip_derived_config_and_events_agree_across_formats() {
  let config = Config {
    firstValue: 7,
    secondValue: text_value("value"),
    secret: 99,
    localOnly: 5,
    writeOnly: false,
    child: Inner { value: 3 },
    kind: Event::Tuple(4, true),
  };
  assert_cross_format_roundtrip(&config);

  let event_unit = Event::Unit;
  assert_cross_format_roundtrip(&event_unit);

  let event_newtype = Event::Newtype(text_value("payload"));
  assert_cross_format_roundtrip(&event_newtype);

  let event_named = Event::Named {
    fullName: 11,
    title: text_value("title"),
    note: text_value("note"),
  };
  assert_cross_format_roundtrip(&event_named);

  let generic = GenericRecord::<i32> {
    value: 8,
    flag: true,
  };
  assert_cross_format_roundtrip(&generic);
}

@test
func roundtrip_builtin_values_agree_across_formats() {
  let unit_value = ();
  assert_cross_format_roundtrip(&unit_value);

  let flag = true;
  assert_cross_format_roundtrip(&flag);

  let number = -42i64;
  assert_cross_format_roundtrip(&number);

  let text = text_value("héllo\nworld");
  assert_cross_format_roundtrip(&text);

  let character = '😀';
  assert_cross_format_roundtrip(&character);

  let single = (9i32,);
  assert_cross_format_roundtrip(&single);

  let pair = (1i32, text_value("two"));
  assert_cross_format_roundtrip(&pair);

  let array = [1i32, 2i32, 3i32];
  assert_cross_format_roundtrip(&array);

  let mut vector = Vec::<i32>::new();
  vector.push(1);
  vector.push(2);
  vector.push(3);
  assert_cross_format_roundtrip(&vector);

  let mut nested = Vec::<Vec<Option<i32>>>::new();
  let mut first_inner = Vec::<Option<i32>>::new();
  first_inner.push(Option::Some(1));
  first_inner.push(Option::None);
  nested.push(first_inner);
  nested.push(Vec::<Option<i32>>::new());
  assert_cross_format_roundtrip(&nested);

  let none: Option<i32> = Option::None;
  assert_cross_format_roundtrip(&none);
  let some: Option<i32> = Option::Some(9);
  assert_cross_format_roundtrip(&some);

  let ok_value: Result<i32, String> = Result::Ok(5);
  assert_cross_format_roundtrip(&ok_value);
  let err_value: Result<i32, String> = Result::Err(text_value("bad"));
  assert_cross_format_roundtrip(&err_value);

  let boxed = boxed_i32(6);
  assert_cross_format_roundtrip(&boxed);

  let mut ordered_map = BTreeMap::<String, i32>::new();
  ordered_map.insert(text_value("b"), 2);
  ordered_map.insert(text_value("a"), 1);
  assert_cross_format_roundtrip(&ordered_map);

  let mut ordered_set = BTreeSet::<i32>::new();
  ordered_set.insert(3);
  ordered_set.insert(1);
  assert_cross_format_roundtrip(&ordered_set);

  let mut hashed_map = HashMap::<String, i32>::new();
  hashed_map.insert(text_value("only"), 1);
  let json_text = encode_json(&hashed_map);
  let binary_bytes = encode_binary(&hashed_map);
  let from_json: HashMap<String, i32> = decode_json(json_text.as_str());
  let from_binary: HashMap<String, i32> = decode_binary(binary_bytes.as_slice());
  let key = text_value("only");
  match from_json.get(&key) {
    Option::Some(value) => assert(*value == 1),
    Option::None => panic("missing JSON hash map entry"),
  }
  match from_binary.get(&key) {
    Option::Some(value) => assert(*value == 1),
    Option::None => panic("missing binary hash map entry"),
  }
}

@test
func roundtrip_helper_inputs_agree_across_formats() {
  let json_text =
    "{\"first_value\":1,\"legacy\":\"two\",\"unknown\":[1,{\"x\":2}],\"secret\":9,\"write_only\":true,\"child\":{\"value\":3},\"kind\":{\"pair\":[4,true]}}";
  let from_json: Config = decode_json(json_text);
  let json_output = encode_json(&from_json);
  assert_eq!(
    json_output.as_str(),
    "{\"first_value\":1,\"explicit\":\"two\",\"write_only\":false,\"child\":{\"value\":3},\"kind\":{\"tuple\":[4,true]}}",
  );

  let binary_bytes = config_binary();
  let from_binary: Config = decode_binary(binary_bytes.as_slice());
  let binary_json_output = encode_json(&from_binary);
  assert_eq!(binary_json_output.as_str(), json_output.as_str());

  let binary_again = encode_binary(&from_binary);
  let json_again: Config = decode_json(json_output.as_str());
  let json_again_bytes = encode_binary(&json_again);
  assert_bytes_equal(json_again_bytes.as_slice(), binary_again.as_slice());

  let strict_json: RoundStrict = decode_json("{\"required\":5}");
  assert(strict_json.required == 5);
  assert(strict_json.optional == 0);
  let mut strict_fields = Vec::<u8>::new();
  push_field_i32(&mut strict_fields, "required", 5);
  let strict_bytes = strict_binary(strict_fields.as_slice(), 1u8);
  let strict_binary_value: RoundStrict = decode_binary(strict_bytes.as_slice());
  assert(strict_binary_value.required == 5);
  assert(strict_binary_value.optional == 0);
  assert_eq!(
    encode_json(&strict_json).as_str(),
    encode_json(&strict_binary_value).as_str(),
  );

  let named_json: Event = decode_json(
    "{\"named\":{\"name\":\"alias\",\"full_name\":11}}",
  );
  let json_named_output = encode_json(&named_json);
  assert_eq!(
    json_named_output.as_str(),
    "{\"named\":{\"full_name\":11,\"title\":\"alias\",\"note\":\"\"}}",
  );
  let mut named_bytes = start_value();
  push_variant_header(&mut named_bytes, "named");
  named_bytes.push(0x26u8);
  named_bytes.push(0x02u8);
  push_field_text(&mut named_bytes, "name", "alias");
  push_field_i32(&mut named_bytes, "full_name", 11);
  let named_binary: Event = decode_binary(named_bytes.as_slice());
  assert_eq!(encode_json(&named_binary).as_str(), json_named_output.as_str());
}

@test
func roundtrip_errors_keep_matching_kinds_paths_and_helper_messages() {
  let missing_json = expect_json_error::<RoundStrict>("{}");
  let mut missing_fields = Vec::<u8>::new();
  let missing_bytes = strict_binary(missing_fields.as_slice(), 0u8);
  let missing_binary = expect_binary_error::<RoundStrict>(missing_bytes.as_slice());
  assert(missing_json.kind() == ErrorKind::MissingField);
  assert(missing_binary.kind() == ErrorKind::MissingField);
  assert_path(&missing_json, ".required");
  assert_path(&missing_binary, ".required");
  assert_message(&missing_json, "missing field \"required\" in struct \"RoundStrict\"");
  assert_message(&missing_binary, "missing field \"required\" in struct \"RoundStrict\"");

  let duplicate_json =
    expect_json_error::<RoundStrict>("{\"required\":1,\"required\":2}");
  let mut duplicate_fields = Vec::<u8>::new();
  push_field_i32(&mut duplicate_fields, "required", 1);
  push_field_i32(&mut duplicate_fields, "required", 2);
  let duplicate_bytes = strict_binary(duplicate_fields.as_slice(), 2u8);
  let duplicate_binary = expect_binary_error::<RoundStrict>(duplicate_bytes.as_slice());
  assert(duplicate_json.kind() == ErrorKind::DuplicateField);
  assert(duplicate_binary.kind() == ErrorKind::DuplicateField);
  assert_path(&duplicate_json, ".required");
  assert_path(&duplicate_binary, ".required");
  assert_message(
    &duplicate_json,
    "duplicate field \"required\" in struct \"RoundStrict\"",
  );
  assert_message(
    &duplicate_binary,
    "duplicate field \"required\" in struct \"RoundStrict\"",
  );

  let unknown_json =
    expect_json_error::<RoundStrict>("{\"required\":1,\"extra\":2}");
  let mut unknown_fields = Vec::<u8>::new();
  push_field_i32(&mut unknown_fields, "required", 1);
  push_field_i32(&mut unknown_fields, "extra", 2);
  let unknown_bytes = strict_binary(unknown_fields.as_slice(), 2u8);
  let unknown_binary = expect_binary_error::<RoundStrict>(unknown_bytes.as_slice());
  assert(unknown_json.kind() == ErrorKind::UnknownField);
  assert(unknown_binary.kind() == ErrorKind::UnknownField);
  assert_path(&unknown_json, ".extra");
  assert_path(&unknown_binary, ".extra");
  assert_message(
    &unknown_json,
    "unknown field \"extra\" in struct \"RoundStrict\"",
  );
  assert_message(
    &unknown_binary,
    "unknown field \"extra\" in struct \"RoundStrict\"",
  );

  let wrong_type_json = expect_json_error::<RoundStrict>("{\"required\":\"bad\"}");
  let mut wrong_type_fields = Vec::<u8>::new();
  push_field_text(&mut wrong_type_fields, "required", "bad");
  let wrong_type_bytes = strict_binary(wrong_type_fields.as_slice(), 1u8);
  let wrong_type_binary =
    expect_binary_error::<RoundStrict>(wrong_type_bytes.as_slice());
  assert(wrong_type_json.kind() == ErrorKind::TypeMismatch);
  assert(wrong_type_binary.kind() == ErrorKind::TypeMismatch);
  assert_path(&wrong_type_json, ".required");
  assert_path(&wrong_type_binary, ".required");

  let unknown_variant_json = expect_json_error::<Event>("{\"missing\":1}");
  let mut unknown_variant_bytes = start_value();
  push_variant_header(&mut unknown_variant_bytes, "missing");
  unknown_variant_bytes.push(0x00u8);
  let unknown_variant_binary =
    expect_binary_error::<Event>(unknown_variant_bytes.as_slice());
  assert(unknown_variant_json.kind() == ErrorKind::UnknownVariant);
  assert(unknown_variant_binary.kind() == ErrorKind::UnknownVariant);
  assert_path(&unknown_variant_json, "::missing");
  assert_path(&unknown_variant_binary, "::missing");
  assert_message(
    &unknown_variant_json,
    "unknown variant \"missing\" for enum \"Event\"",
  );
  assert_message(
    &unknown_variant_binary,
    "unknown variant \"missing\" for enum \"Event\"",
  );

  let unit_value = Event::Unit;
  let json_unit = encode_json(&unit_value);
  let binary_unit = encode_binary(&unit_value);
  let decoded_json: Event = decode_json(json_unit.as_str());
  let decoded_binary: Event = decode_binary(binary_unit.as_slice());
  assert_eq!(encode_json(&decoded_json).as_str(), "\"unit\"");
  assert_eq!(encode_json(&decoded_binary).as_str(), "\"unit\"");
}
