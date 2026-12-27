// Integration tests for resource limits in JSON and binary: default and custom
// limits, zero limits, exact boundaries for strings, numbers, collections,
// maps, structs, and depth, skip_value enforcement, and early rejection of
// oversized lengths and counts.

use seal_serialize::Deserialize;
use seal_serialize::Error;
use seal_serialize::ErrorKind;
use seal_serialize::Limits;
use seal_serialize::Serialize;
use seal_serialize::Serializer;
use seal_serialize::VariantShape;
use seal_serialize::binary;
use seal_serialize::json;
use std::btreemap::BTreeMap;
use std::btreeset::BTreeSet;
use std::option::Option;
use std::result::Result;
use std::string::String;
use std::vec::Vec;

@derive(Serialize, Deserialize)
struct Point {
  x: i32,
  y: i32,
}

@derive(Serialize, Deserialize)
enum Shape {
  Unit,
  Newtype(i32),
  Tuple(i32, i32),
  Named { a: i32, b: bool },
}

@derive(Serialize, Deserialize)
enum Nest {
  Leaf,
  Seq(Vec<Nest>),
}

@derive(Serialize, Deserialize)
struct Empty {}

struct HugeSeq {
  len: usize,
}

impl Serialize for HugeSeq {
  func serialize<S: Serializer>(
    self: *HugeSeq,
    serializer: *mut S,
  ) -> Result<(), Error> {
    serializer.serialize_seq(Option::Some((*self).len))
  }
}

struct HugeMap {
  len: usize,
}

impl Serialize for HugeMap {
  func serialize<S: Serializer>(
    self: *HugeMap,
    serializer: *mut S,
  ) -> Result<(), Error> {
    serializer.serialize_map(Option::Some((*self).len))
  }
}

struct HugeStruct {
  len: usize,
}

impl Serialize for HugeStruct {
  func serialize<S: Serializer>(
    self: *HugeStruct,
    serializer: *mut S,
  ) -> Result<(), Error> {
    serializer.serialize_struct("Huge", (*self).len)
  }
}

struct HugeVariant {
  len: usize,
}

impl Serialize for HugeVariant {
  func serialize<S: Serializer>(
    self: *HugeVariant,
    serializer: *mut S,
  ) -> Result<(), Error> {
    serializer.serialize_variant("Shape", "Tuple", VariantShape::Tuple, (*self).len)
  }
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

func encode_json_with<T: Serialize + ?Sized>(value: *T, limits: Limits) -> String {
  match json::to_string_with(value, limits) {
    Result::Ok(text) => text,
    Result::Err(error) => {
      let message = error_text(&error);
      panic(message.as_str())
    }
  }
}

func decode_json_with<T: Deserialize>(text: *str, limits: Limits) -> T {
  match json::from_str_with::<T>(text, limits) {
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

func encode_binary_with<T: Serialize + ?Sized>(value: *T, limits: Limits) -> Vec<u8> {
  match binary::to_bytes_with(value, limits) {
    Result::Ok(bytes) => bytes,
    Result::Err(error) => {
      let message = error_text(&error);
      panic(message.as_str())
    }
  }
}

func decode_binary_with<T: Deserialize>(bytes: *[u8], limits: Limits) -> T {
  match binary::from_bytes_with::<T>(bytes, limits) {
    Result::Ok(value) => value,
    Result::Err(error) => {
      let message = error_text(&error);
      panic(message.as_str())
    }
  }
}

func expect_json_encode_error_with<T: Serialize + ?Sized>(
  value: *T,
  limits: Limits,
) -> Error {
  match json::to_string_with(value, limits) {
    Result::Ok(_) => panic("expected a JSON encode error"),
    Result::Err(error) => error,
  }
}

func expect_json_decode_error_with<T: Deserialize>(
  text: *str,
  limits: Limits,
) -> Error {
  match json::from_str_with::<T>(text, limits) {
    Result::Ok(_) => panic("expected a JSON decode error"),
    Result::Err(error) => error,
  }
}

func expect_binary_encode_error_with<T: Serialize + ?Sized>(
  value: *T,
  limits: Limits,
) -> Error {
  match binary::to_bytes_with(value, limits) {
    Result::Ok(_) => panic("expected a binary encode error"),
    Result::Err(error) => error,
  }
}

func expect_binary_decode_error_with<T: Deserialize>(
  bytes: *[u8],
  limits: Limits,
) -> Error {
  match binary::from_bytes_with::<T>(bytes, limits) {
    Result::Ok(_) => panic("expected a binary decode error"),
    Result::Err(error) => error,
  }
}

func assert_both_encode_limit<T: Serialize + ?Sized>(
  value: *T,
  limits: Limits,
  expected: ErrorKind,
) {
  let json_error = expect_json_encode_error_with(value, limits);
  let binary_error = expect_binary_encode_error_with(value, limits);
  assert(json_error.kind() == expected);
  assert(binary_error.kind() == expected);
}

func assert_both_decode_limit<T: Serialize + Deserialize>(
  value: *T,
  limits: Limits,
  expected: ErrorKind,
) {
  let json_text = encode_json(value);
  let binary_bytes = encode_binary(value);
  let json_error = expect_json_decode_error_with::<T>(json_text.as_str(), limits);
  let binary_error =
    expect_binary_decode_error_with::<T>(binary_bytes.as_slice(), limits);
  assert(json_error.kind() == expected);
  assert(binary_error.kind() == expected);
}

func assert_both_limit<T: Serialize + Deserialize>(
  value: *T,
  limits: Limits,
  expected: ErrorKind,
) {
  assert_both_encode_limit(value, limits, expected);
  assert_both_decode_limit(value, limits, expected);
}

func assert_both_roundtrip_ok<T: Serialize + Deserialize>(
  value: *T,
  limits: Limits,
) -> (T, T) {
  let json_text = encode_json_with(value, limits);
  let from_json: T = decode_json_with(json_text.as_str(), limits);
  let binary_bytes = encode_binary_with(value, limits);
  let from_binary: T = decode_binary_with(binary_bytes.as_slice(), limits);
  (from_json, from_binary)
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

func start_value() -> Vec<u8> {
  let mut bytes = Vec::<u8>::new();
  bytes.push(0x53u8);
  bytes.push(0x4Cu8);
  bytes.push(0x53u8);
  bytes.push(0x42u8);
  bytes.push(0x01u8);
  bytes
}

func push_varint(out: *mut Vec<u8>, value: u64) {
  let mut remaining = value;
  while remaining >= 0x80u64 {
    (*out).push(((remaining & 0x7Fu64) as u8) | 0x80u8);
    remaining = remaining >> 7u64;
  }
  (*out).push(remaining as u8);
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

func point_with_extra_binary(extra: *[u8]) -> Vec<u8> {
  let mut bytes = start_value();
  bytes.push(0x26u8);
  bytes.push(0x03u8);
  push_field_i32(&mut bytes, "x", 1);
  push_name(&mut bytes, "extra");
  bytes.extend_from_slice(extra);
  push_field_i32(&mut bytes, "y", 2);
  bytes
}

func nest_payload(depth: usize) -> Vec<u8> {
  let mut payload = Vec::<u8>::new();
  payload.push(0x27u8);
  push_name(&mut payload, "Leaf");
  payload.push(0x00u8);
  let mut index: usize = 0;
  while index < depth {
    let mut wrapped = Vec::<u8>::new();
    wrapped.push(0x27u8);
    push_name(&mut wrapped, "Seq");
    wrapped.push(0x24u8);
    wrapped.push(0x01u8);
    wrapped.extend_from_slice(payload.as_slice());
    payload = wrapped;
    index += 1usize;
  }
  payload
}

func nest_json(depth: usize) -> String {
  let mut text = String::new();
  text.push_str("\"Leaf\"");
  let mut index: usize = 0;
  while index < depth {
    let mut wrapped = String::new();
    wrapped.push_str("{\"Seq\":[");
    wrapped.push_str(text.as_str());
    wrapped.push_str("]}");
    text = wrapped;
    index += 1usize;
  }
  text
}

func binary_with_payload(payload: *[u8]) -> Vec<u8> {
  let mut bytes = start_value();
  bytes.extend_from_slice(payload);
  bytes
}

func text_value(value: *str) -> String {
  match String::from_str(value) {
    Result::Ok(text) => text,
    Result::Err(_) => panic("string allocation failed"),
  }
}

@test
func limits_defaults_apply_to_both_formats() {
  let defaults = Limits::new();
  assert(defaults == Limits::default());
  assert_eq!(defaults.max_depth, 128usize);
  assert_eq!(defaults.max_collection, 1_048_576usize);
  assert_eq!(defaults.max_string_bytes, 67_108_864usize);
  assert_eq!(defaults.max_number_bytes, 4_096usize);

  let mut number = String::new();
  number.push('1');
  number.push('.');
  let mut digit: usize = 0;
  while digit < 4_094usize {
    number.push('0');
    digit += 1usize;
  }
  assert_eq!(number.len(), 4_096usize);
  match json::from_str_with::<f64>(number.as_str(), defaults) {
    Result::Ok(value) => assert(value == 1.0f64),
    Result::Err(error) => {
      let message = error_text(&error);
      panic(message.as_str());
    }
  }
  number.push('0');
  let number_error = expect_json_decode_error_with::<f64>(number.as_str(), defaults);
  assert(number_error.kind() == ErrorKind::LengthLimit);

  let too_many = 1_048_577usize;
  let huge_seq = HugeSeq { len: too_many };
  assert_both_encode_limit(&huge_seq, defaults, ErrorKind::LengthLimit);
  let huge_map = HugeMap { len: too_many };
  assert_both_encode_limit(&huge_map, defaults, ErrorKind::LengthLimit);
  let huge_struct = HugeStruct { len: too_many };
  assert_both_encode_limit(&huge_struct, defaults, ErrorKind::LengthLimit);
  let huge_variant = HugeVariant { len: too_many };
  assert_both_encode_limit(&huge_variant, defaults, ErrorKind::LengthLimit);

  let mut seq_count = start_value();
  seq_count.push(0x24u8);
  push_varint(&mut seq_count, 1_048_577u64);
  let seq_error =
    expect_binary_decode_error_with::<Vec<i32>>(seq_count.as_slice(), defaults);
  assert(seq_error.kind() == ErrorKind::LengthLimit);

  let mut string_length = start_value();
  string_length.push(0x23u8);
  push_varint(&mut string_length, 67_108_865u64);
  let string_error =
    expect_binary_decode_error_with::<String>(string_length.as_slice(), defaults);
  assert(string_error.kind() == ErrorKind::LengthLimit);

  let deep_payload = nest_payload(80usize);
  let deep_binary = binary_with_payload(deep_payload.as_slice());
  let binary_depth =
    expect_binary_decode_error_with::<Nest>(deep_binary.as_slice(), defaults);
  assert(binary_depth.kind() == ErrorKind::DepthLimit);

  let deep_json = nest_json(80usize);
  let json_depth = expect_json_decode_error_with::<Nest>(deep_json.as_str(), defaults);
  assert(json_depth.kind() == ErrorKind::DepthLimit);
}

@test
func limits_zero_permits_only_empty_strings_collections_and_scalars() {
  let zero = custom_limits(0usize, 0usize, 0usize, 0usize);

  let flag = true;
  let _ = assert_both_roundtrip_ok(&flag, zero);
  let unit_value = ();
  let _ = assert_both_roundtrip_ok(&unit_value, zero);
  let empty_text = String::new();
  let _ = assert_both_roundtrip_ok(&empty_text, zero);

  let zero_container = custom_limits(1usize, 0usize, 0usize, 0usize);
  let empty_vector = Vec::<i32>::new();
  let _ = assert_both_roundtrip_ok(&empty_vector, zero_container);
  let empty_map = BTreeMap::<String, i32>::new();
  let _ = assert_both_roundtrip_ok(&empty_map, zero_container);
  let empty_set = BTreeSet::<i32>::new();
  let _ = assert_both_roundtrip_ok(&empty_set, zero_container);
  let empty_struct = Empty {};
  let _ = assert_both_roundtrip_ok(&empty_struct, zero_container);

  let non_empty_text = text_value("a");
  assert_both_encode_limit(&non_empty_text, zero, ErrorKind::LengthLimit);
  let non_empty_depth = custom_limits(8usize, 8usize, 0usize, 0usize);
  assert_both_decode_limit(&non_empty_text, non_empty_depth, ErrorKind::LengthLimit);

  let mut non_empty_vector = Vec::<i32>::new();
  non_empty_vector.push(1);
  let zero_collection = custom_limits(8usize, 0usize, 64usize, 64usize);
  assert_both_limit(&non_empty_vector, zero_collection, ErrorKind::LengthLimit);
  let mut non_empty_map = BTreeMap::<String, i32>::new();
  non_empty_map.insert(text_value("a"), 1);
  assert_both_limit(&non_empty_map, zero_collection, ErrorKind::LengthLimit);

  let zero_depth_only = custom_limits(0usize, 8usize, 64usize, 64usize);
  let point = Point { x: 1, y: 2 };
  assert_both_limit(&point, zero_depth_only, ErrorKind::DepthLimit);
  let none: Option<i32> = Option::None;
  assert_both_limit(&none, zero_depth_only, ErrorKind::DepthLimit);
  let unit_variant = Shape::Unit;
  assert_both_limit(&unit_variant, zero_depth_only, ErrorKind::DepthLimit);
}

@test
func limits_string_boundaries_match_both_formats() {
  let text = text_value("abc");
  let string_three = custom_limits(8usize, 8usize, 3usize, 64usize);
  let string_two = custom_limits(8usize, 8usize, 2usize, 64usize);
  let decoded = assert_both_roundtrip_ok(&text, string_three);
  assert_eq!(decoded.0.as_str(), "abc");
  assert_eq!(decoded.1.as_str(), "abc");
  assert_both_limit(&text, string_two, ErrorKind::LengthLimit);

  let point = Point { x: 1, y: 2 };
  let field_one = custom_limits(8usize, 8usize, 1usize, 64usize);
  let field_zero = custom_limits(8usize, 8usize, 0usize, 64usize);
  let point_decoded = assert_both_roundtrip_ok(&point, field_one);
  assert(point_decoded.0.x == 1);
  assert(point_decoded.1.y == 2);
  assert_both_limit(&point, field_zero, ErrorKind::LengthLimit);

  let unit_variant = Shape::Unit;
  let variant_four = custom_limits(8usize, 8usize, 4usize, 64usize);
  let variant_three = custom_limits(8usize, 8usize, 3usize, 64usize);
  let _ = assert_both_roundtrip_ok(&unit_variant, variant_four);
  assert_both_limit(&unit_variant, variant_three, ErrorKind::LengthLimit);

  let empty_struct = Empty {};
  let empty_limits = custom_limits(1usize, 0usize, 0usize, 0usize);
  let _ = assert_both_roundtrip_ok(&empty_struct, empty_limits);

  let json_char = 'a';
  match json::to_string_with(&json_char, string_two) {
    Result::Ok(text) => assert_eq!(text.as_str(), "\"a\""),
    Result::Err(_) => panic("a one-byte char must fit max_string_bytes two"),
  }
  let wide_char = '\u{1F600}';
  let char_error = expect_json_encode_error_with(&wide_char, string_three);
  assert(char_error.kind() == ErrorKind::LengthLimit);
}

@test
func limits_collection_boundaries_match_both_formats() {
  let mut vector = Vec::<i32>::new();
  vector.push(1);
  vector.push(2);
  let collection_two = custom_limits(8usize, 2usize, 64usize, 64usize);
  let collection_one = custom_limits(8usize, 1usize, 64usize, 64usize);
  let vector_decoded = assert_both_roundtrip_ok(&vector, collection_two);
  assert_eq!(vector_decoded.0.len(), 2usize);
  assert_eq!(vector_decoded.1.len(), 2usize);
  assert_both_limit(&vector, collection_one, ErrorKind::LengthLimit);

  let mut map = BTreeMap::<String, i32>::new();
  map.insert(text_value("a"), 1);
  map.insert(text_value("b"), 2);
  let map_decoded = assert_both_roundtrip_ok(&map, collection_two);
  assert_eq!(map_decoded.0.len(), 2usize);
  assert_eq!(map_decoded.1.len(), 2usize);
  assert_both_limit(&map, collection_one, ErrorKind::LengthLimit);

  let mut set = BTreeSet::<i32>::new();
  set.insert(1);
  set.insert(2);
  let set_decoded = assert_both_roundtrip_ok(&set, collection_two);
  assert_eq!(set_decoded.0.len(), 2usize);
  assert_eq!(set_decoded.1.len(), 2usize);
  assert_both_limit(&set, collection_one, ErrorKind::LengthLimit);

  let point = Point { x: 1, y: 2 };
  let point_decoded = assert_both_roundtrip_ok(&point, collection_two);
  assert(point_decoded.0.y == 2);
  assert(point_decoded.1.x == 1);
  assert_both_limit(&point, collection_one, ErrorKind::LengthLimit);

  let empty_struct = Empty {};
  let empty_limits = custom_limits(1usize, 0usize, 64usize, 64usize);
  let _ = assert_both_roundtrip_ok(&empty_struct, empty_limits);

  let tuple_variant = Shape::Tuple(1, 2);
  let tuple_decoded = assert_both_roundtrip_ok(&tuple_variant, collection_two);
  match tuple_decoded.0 {
    Shape::Tuple(first, second) => {
      assert(first == 1);
      assert(second == 2);
    }
    _ => panic("expected the tuple variant"),
  }
  match tuple_decoded.1 {
    Shape::Tuple(first, second) => {
      assert(first == 1);
      assert(second == 2);
    }
    _ => panic("expected the tuple variant"),
  }
  assert_both_limit(&tuple_variant, collection_one, ErrorKind::LengthLimit);

  let named_variant = Shape::Named { a: 1, b: true };
  let _ = assert_both_roundtrip_ok(&named_variant, collection_two);
  assert_both_limit(&named_variant, collection_one, ErrorKind::LengthLimit);
}

@test
func limits_depth_boundaries_match_both_formats() {
  let scalar = 7i32;
  let zero_depth = custom_limits(0usize, 8usize, 64usize, 64usize);
  let scalar_decoded = assert_both_roundtrip_ok(&scalar, zero_depth);
  assert(scalar_decoded.0 == 7);
  assert(scalar_decoded.1 == 7);

  let depth_one = custom_limits(1usize, 8usize, 64usize, 64usize);
  let depth_two = custom_limits(2usize, 8usize, 64usize, 64usize);

  let point = Point { x: 1, y: 2 };
  let point_decoded = assert_both_roundtrip_ok(&point, depth_one);
  assert(point_decoded.0.x == 1);
  assert(point_decoded.1.y == 2);
  assert_both_limit(&point, zero_depth, ErrorKind::DepthLimit);

  let none: Option<i32> = Option::None;
  let _ = assert_both_roundtrip_ok(&none, depth_one);
  assert_both_limit(&none, zero_depth, ErrorKind::DepthLimit);
  let some: Option<i32> = Option::Some(5);
  let _ = assert_both_roundtrip_ok(&some, depth_one);
  assert_both_limit(&some, zero_depth, ErrorKind::DepthLimit);

  let mut nested = Vec::<Vec<i32>>::new();
  let mut inner = Vec::<i32>::new();
  inner.push(1);
  nested.push(inner);
  let nested_decoded = assert_both_roundtrip_ok(&nested, depth_two);
  assert_eq!(nested_decoded.0.len(), 1usize);
  assert_eq!(nested_decoded.1.len(), 1usize);
  assert_both_limit(&nested, depth_one, ErrorKind::DepthLimit);

  let unit_variant = Shape::Unit;
  let _ = assert_both_roundtrip_ok(&unit_variant, depth_one);
  assert_both_limit(&unit_variant, zero_depth, ErrorKind::DepthLimit);

  let tuple_variant = Shape::Tuple(1, 2);
  let _ = assert_both_roundtrip_ok(&tuple_variant, depth_two);
  assert_both_limit(&tuple_variant, depth_one, ErrorKind::DepthLimit);

  let ok_result: Result<i32, String> = Result::Ok(7);
  let _ = assert_both_roundtrip_ok(&ok_result, depth_one);
  assert_both_limit(&ok_result, zero_depth, ErrorKind::DepthLimit);
}

@test
func limits_number_bytes_apply_only_to_json() {
  let number_three = custom_limits(8usize, 8usize, 64usize, 3usize);
  let number_two = custom_limits(8usize, 8usize, 64usize, 2usize);

  let short = 123i32;
  let json_short = json::to_string_with(&short, number_three);
  match json_short {
    Result::Ok(text) => assert_eq!(text.as_str(), "123"),
    Result::Err(_) => panic("123 must fit max_number_bytes three"),
  }
  match json::from_str_with::<i32>("123", number_three) {
    Result::Ok(value) => assert_eq!(value, 123),
    Result::Err(_) => panic("123 must decode with max_number_bytes three"),
  }
  let negative = -12i32;
  match json::to_string_with(&negative, number_three) {
    Result::Ok(text) => assert_eq!(text.as_str(), "-12"),
    Result::Err(_) => panic("-12 must fit max_number_bytes three"),
  }
  let float = 1.5f64;
  match json::to_string_with(&float, number_three) {
    Result::Ok(text) => assert_eq!(text.as_str(), "1.5"),
    Result::Err(_) => panic("1.5 must fit max_number_bytes three"),
  }

  let long = 1234i32;
  assert(
    expect_json_encode_error_with(&long, number_three).kind()
      == ErrorKind::LengthLimit,
  );
  assert(
    expect_json_decode_error_with::<i32>("1234", number_three).kind()
      == ErrorKind::LengthLimit,
  );
  assert(
    expect_json_encode_error_with(&negative, number_two).kind()
      == ErrorKind::LengthLimit,
  );
  assert(
    expect_json_decode_error_with::<i32>("-12", number_two).kind()
      == ErrorKind::LengthLimit,
  );
  let over_float = 1.25f64;
  assert(
    expect_json_encode_error_with(&over_float, number_two).kind()
      == ErrorKind::LengthLimit,
  );
  assert(
    expect_json_decode_error_with::<f64>("1.25", number_two).kind()
      == ErrorKind::LengthLimit,
  );

  let number_zero = custom_limits(8usize, 8usize, 64usize, 0usize);
  let binary_value = 1234i64;
  let binary_bytes = encode_binary_with(&binary_value, number_zero);
  let decoded = decode_binary_with::<i64>(binary_bytes.as_slice(), number_zero);
  assert(decoded == 1234i64);
  assert(
    expect_json_encode_error_with(&binary_value, number_zero).kind()
      == ErrorKind::LengthLimit,
  );
  assert(
    expect_json_decode_error_with::<i64>("1234", number_zero).kind()
      == ErrorKind::LengthLimit,
  );
}

@test
func limits_skip_value_enforces_limits_in_both_formats() {
  let collection_json =
    "{\"x\":1,\"extra\":[1,2,3,4],\"y\":2}";
  let mut extra_seq = Vec::<u8>::new();
  extra_seq.push(0x24u8);
  extra_seq.push(0x04u8);
  push_i32(&mut extra_seq, 1);
  push_i32(&mut extra_seq, 2);
  push_i32(&mut extra_seq, 3);
  push_i32(&mut extra_seq, 4);
  let collection_binary = point_with_extra_binary(extra_seq.as_slice());
  let collection_limits = custom_limits(64usize, 3usize, 64usize, 64usize);
  let json_collection = expect_json_decode_error_with::<Point>(
    collection_json,
    collection_limits,
  );
  let binary_collection = expect_binary_decode_error_with::<Point>(
    collection_binary.as_slice(),
    collection_limits,
  );
  assert(json_collection.kind() == ErrorKind::LengthLimit);
  assert(binary_collection.kind() == ErrorKind::LengthLimit);

  let string_json = "{\"x\":1,\"extra\":\"longer\",\"y\":2}";
  let mut extra_string = Vec::<u8>::new();
  push_text_payload(&mut extra_string, "longer");
  let string_binary = point_with_extra_binary(extra_string.as_slice());
  let string_limits = custom_limits(64usize, 8usize, 5usize, 64usize);
  let json_string =
    expect_json_decode_error_with::<Point>(string_json, string_limits);
  let binary_string = expect_binary_decode_error_with::<Point>(
    string_binary.as_slice(),
    string_limits,
  );
  assert(json_string.kind() == ErrorKind::LengthLimit);
  assert(binary_string.kind() == ErrorKind::LengthLimit);

  let depth_json = "{\"x\":1,\"extra\":[[1]],\"y\":2}";
  let mut extra_depth = Vec::<u8>::new();
  extra_depth.push(0x24u8);
  extra_depth.push(0x01u8);
  extra_depth.push(0x24u8);
  extra_depth.push(0x01u8);
  push_i32(&mut extra_depth, 1);
  let depth_binary = point_with_extra_binary(extra_depth.as_slice());
  let depth_two = custom_limits(2usize, 8usize, 64usize, 64usize);
  let depth_three = custom_limits(3usize, 8usize, 64usize, 64usize);
  let json_depth =
    expect_json_decode_error_with::<Point>(depth_json, depth_two);
  let binary_depth = expect_binary_decode_error_with::<Point>(
    depth_binary.as_slice(),
    depth_two,
  );
  assert(json_depth.kind() == ErrorKind::DepthLimit);
  assert(binary_depth.kind() == ErrorKind::DepthLimit);

  let json_ok: Point = decode_json_with(depth_json, depth_three);
  let binary_ok: Point = decode_binary_with(depth_binary.as_slice(), depth_three);
  assert(json_ok.x == 1);
  assert(json_ok.y == 2);
  assert(binary_ok.x == 1);
  assert(binary_ok.y == 2);
}

@test
func limits_reject_large_lengths_and_counts_early() {
  let defaults = Limits::new();
  let mut seq_count = start_value();
  seq_count.push(0x24u8);
  push_varint(&mut seq_count, 1_048_577u64);
  let seq_error =
    expect_binary_decode_error_with::<Vec<i32>>(seq_count.as_slice(), defaults);
  assert(seq_error.kind() == ErrorKind::LengthLimit);

  let mut map_count = start_value();
  map_count.push(0x25u8);
  push_varint(&mut map_count, 1_000_000u64);
  let map_error = expect_binary_decode_error_with::<BTreeMap<i32, i32>>(
    map_count.as_slice(),
    defaults,
  );
  assert(map_error.kind() == ErrorKind::LengthLimit);

  let mut struct_count = start_value();
  struct_count.push(0x26u8);
  push_varint(&mut struct_count, 1_000_000u64);
  let struct_error =
    expect_binary_decode_error_with::<Point>(struct_count.as_slice(), defaults);
  assert(struct_error.kind() == ErrorKind::LengthLimit);

  let mut string_too_large = start_value();
  string_too_large.push(0x23u8);
  push_varint(&mut string_too_large, 67_108_865u64);
  let string_limit =
    expect_binary_decode_error_with::<String>(string_too_large.as_slice(), defaults);
  assert(string_limit.kind() == ErrorKind::LengthLimit);

  let mut string_truncated = start_value();
  string_truncated.push(0x23u8);
  push_varint(&mut string_truncated, 60_000_000u64);
  let string_end =
    expect_binary_decode_error_with::<String>(string_truncated.as_slice(), defaults);
  assert(string_end.kind() == ErrorKind::UnexpectedEnd);

  let huge_seq = HugeSeq { len: 1_000_000_000usize };
  assert_both_encode_limit(&huge_seq, defaults, ErrorKind::LengthLimit);

  let zero_collection = custom_limits(8usize, 0usize, 64usize, 64usize);
  let mut empty_seq = start_value();
  empty_seq.push(0x24u8);
  empty_seq.push(0x00u8);
  let decoded_empty =
    decode_binary_with::<Vec<i32>>(empty_seq.as_slice(), zero_collection);
  assert(decoded_empty.is_empty());
  let mut one_seq = start_value();
  one_seq.push(0x24u8);
  one_seq.push(0x01u8);
  let one_error = expect_binary_decode_error_with::<Vec<i32>>(
    one_seq.as_slice(),
    zero_collection,
  );
  assert(one_error.kind() == ErrorKind::LengthLimit);

  let string_five = text_value("aaaaa");
  let string_four = custom_limits(8usize, 8usize, 4usize, 64usize);
  let json_string_error =
    expect_json_encode_error_with(&string_five, string_four);
  assert(json_string_error.kind() == ErrorKind::LengthLimit);
  let json_string_decode =
    expect_json_decode_error_with::<String>("\"aaaaa\"", string_four);
  assert(json_string_decode.kind() == ErrorKind::LengthLimit);
  let json_number_decode =
    expect_json_decode_error_with::<i32>("123", custom_limits(8usize, 8usize, 64usize, 2usize));
  assert(json_number_decode.kind() == ErrorKind::LengthLimit);
}
