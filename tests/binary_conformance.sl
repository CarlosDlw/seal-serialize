// Integration tests for binary conformance and adversarial input: exhaustive
// truncation, mutations, canonical varints, oversized lengths and counts, tag
// validation, invalid scalars and UTF-8, skipped unknown fields, duplicates,
// trailing bytes, depth attacks, and limit boundaries.

use seal_serialize::Deserialize;
use seal_serialize::Error;
use seal_serialize::ErrorKind;
use seal_serialize::Limits;
use seal_serialize::Serialize;
use seal_serialize::binary;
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

func error_text(error: *Error) -> String {
  format!("error: {}", error)
}

func encode<T: Serialize + ?Sized>(value: *T) -> Vec<u8> {
  match binary::to_bytes(value) {
    Result::Ok(bytes) => bytes,
    Result::Err(error) => {
      let message = error_text(&error);
      panic(message.as_str())
    }
  }
}

func encode_with<T: Serialize + ?Sized>(value: *T, limits: Limits) -> Vec<u8> {
  match binary::to_bytes_with(value, limits) {
    Result::Ok(bytes) => bytes,
    Result::Err(error) => {
      let message = error_text(&error);
      panic(message.as_str())
    }
  }
}

func decode<T: Deserialize>(bytes: *[u8]) -> T {
  match binary::from_bytes::<T>(bytes) {
    Result::Ok(value) => value,
    Result::Err(error) => {
      let message = error_text(&error);
      panic(message.as_str())
    }
  }
}

func decode_with<T: Deserialize>(bytes: *[u8], limits: Limits) -> T {
  match binary::from_bytes_with::<T>(bytes, limits) {
    Result::Ok(value) => value,
    Result::Err(error) => {
      let message = error_text(&error);
      panic(message.as_str())
    }
  }
}

func expect_decode_error<T: Deserialize>(bytes: *[u8]) -> Error {
  match binary::from_bytes::<T>(bytes) {
    Result::Ok(_) => panic("expected a decode error"),
    Result::Err(error) => error,
  }
}

func expect_decode_error_with<T: Deserialize>(bytes: *[u8], limits: Limits) -> Error {
  match binary::from_bytes_with::<T>(bytes, limits) {
    Result::Ok(_) => panic("expected a decode error"),
    Result::Err(error) => error,
  }
}

func expect_encode_error<T: Serialize + ?Sized>(value: *T) -> Error {
  match binary::to_bytes(value) {
    Result::Ok(_) => panic("expected an encode error"),
    Result::Err(error) => error,
  }
}

func expect_encode_error_with<T: Serialize + ?Sized>(
  value: *T,
  limits: Limits,
) -> Error {
  match binary::to_bytes_with(value, limits) {
    Result::Ok(_) => panic("expected an encode error"),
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

func value_payload(payload: *[u8]) -> Vec<u8> {
  let mut bytes = start_value();
  bytes.extend_from_slice(payload);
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

func push_field_bool(out: *mut Vec<u8>, name: *str, value: bool) {
  push_name(out, name);
  push_bool(out, value);
}

func push_variant_header(out: *mut Vec<u8>, name: *str) {
  (*out).push(0x27u8);
  push_name(out, name);
}

func point_with_extra(extra: *[u8]) -> Vec<u8> {
  let mut bytes = start_value();
  bytes.push(0x26u8);
  bytes.push(0x03u8);
  push_field_i32(&mut bytes, "x", 1);
  push_name(&mut bytes, "extra");
  bytes.extend_from_slice(extra);
  push_field_i32(&mut bytes, "y", 2);
  bytes
}

func point_with_extra_tail(extra: *[u8]) -> Vec<u8> {
  let mut bytes = start_value();
  bytes.push(0x26u8);
  bytes.push(0x02u8);
  push_field_i32(&mut bytes, "x", 1);
  push_name(&mut bytes, "extra");
  bytes.extend_from_slice(extra);
  bytes
}

func point_duplicate() -> Vec<u8> {
  let mut bytes = start_value();
  bytes.push(0x26u8);
  bytes.push(0x03u8);
  push_field_i32(&mut bytes, "x", 1);
  push_field_i32(&mut bytes, "x", 2);
  push_field_i32(&mut bytes, "y", 3);
  bytes
}

func nest_payload(depth: usize) -> Vec<u8> {
  let mut payload = Vec::<u8>::new();
  push_variant_header(&mut payload, "Leaf");
  payload.push(0x00u8);
  let mut index: usize = 0;
  while index < depth {
    let mut wrapped = Vec::<u8>::new();
    push_variant_header(&mut wrapped, "Seq");
    wrapped.push(0x24u8);
    wrapped.push(0x01u8);
    wrapped.extend_from_slice(payload.as_slice());
    payload = wrapped;
    index += 1usize;
  }
  payload
}

func nested_sequence_payload(depth: usize) -> Vec<u8> {
  let mut payload = Vec::<u8>::new();
  payload.push(0x00u8);
  let mut index: usize = 0;
  while index < depth {
    let mut wrapped = Vec::<u8>::new();
    wrapped.push(0x24u8);
    wrapped.push(0x01u8);
    wrapped.extend_from_slice(payload.as_slice());
    payload = wrapped;
    index += 1usize;
  }
  payload
}

func is_assigned_tag(tag: u8) -> bool {
  if tag <= 0x03u8 {
    return true;
  }
  if tag >= 0x10u8 && tag <= 0x15u8 {
    return true;
  }
  if tag >= 0x18u8 && tag <= 0x1Du8 {
    return true;
  }
  tag >= 0x20u8 && tag <= 0x27u8
}

func check_truncations<T: Deserialize>(bytes: *[u8]) {
  let mut length: usize = 0;
  while length < bytes.len() {
    let prefix = &bytes[0..length];
    match binary::from_bytes::<T>(prefix) {
      Result::Ok(_) => panic("a truncated encoding must not decode"),
      Result::Err(_) => {}
    }
    length += 1usize;
  }
}

func check_trailing<T: Deserialize>(bytes: *[u8]) {
  let mut with_zero = Vec::<u8>::new();
  with_zero.extend_from_slice(bytes);
  with_zero.push(0x00u8);
  let zero_error = expect_decode_error::<T>(with_zero.as_slice());
  assert(zero_error.kind() == ErrorKind::TrailingData);
  assert_eq!(zero_error.offset(), bytes.len());

  let mut with_high = Vec::<u8>::new();
  with_high.extend_from_slice(bytes);
  with_high.push(0xFFu8);
  let high_error = expect_decode_error::<T>(with_high.as_slice());
  assert(high_error.kind() == ErrorKind::TrailingData);
  assert_eq!(high_error.offset(), bytes.len());
}

func check_corruptions<T: Deserialize>(bytes: *[u8]) {
  let replacements: [u8; 5] = [0x00u8, 0x01u8, 0x7Fu8, 0x80u8, 0xFFu8];
  let mut index: usize = 0;
  while index < bytes.len() {
    let mut replacement_index: usize = 0;
    while replacement_index < 5usize {
      let mut mutated = Vec::<u8>::new();
      mutated.extend_from_slice(bytes);
      mutated[index] = replacements[replacement_index];
      match binary::from_bytes::<T>(mutated.as_slice()) {
        Result::Ok(_) => {}
        Result::Err(_) => {}
      }
      replacement_index += 1usize;
    }
    index += 1usize;
  }
}

@test
func binary_conformance_truncation_corruption_and_trailing_cover_corpus() {
  let mut vector = Vec::<i32>::new();
  vector.push(1);
  vector.push(-2);
  vector.push(3);
  let vector_bytes = encode(&vector);
  check_truncations::<Vec<i32>>(vector_bytes.as_slice());
  check_trailing::<Vec<i32>>(vector_bytes.as_slice());
  check_corruptions::<Vec<i32>>(vector_bytes.as_slice());

  let mut map = BTreeMap::<i32, String>::new();
  map.insert(1, text_value("one"));
  map.insert(2, text_value("two"));
  let map_bytes = encode(&map);
  check_truncations::<BTreeMap<i32, String>>(map_bytes.as_slice());
  check_trailing::<BTreeMap<i32, String>>(map_bytes.as_slice());
  check_corruptions::<BTreeMap<i32, String>>(map_bytes.as_slice());

  let mut set = BTreeSet::<i32>::new();
  set.insert(1);
  set.insert(2);
  let set_bytes = encode(&set);
  check_truncations::<BTreeSet<i32>>(set_bytes.as_slice());
  check_trailing::<BTreeSet<i32>>(set_bytes.as_slice());

  let point = Point { x: 1, y: -2 };
  let point_bytes = encode(&point);
  check_truncations::<Point>(point_bytes.as_slice());
  check_trailing::<Point>(point_bytes.as_slice());
  check_corruptions::<Point>(point_bytes.as_slice());

  let shape_unit = Shape::Unit;
  let shape_unit_bytes = encode(&shape_unit);
  check_truncations::<Shape>(shape_unit_bytes.as_slice());
  check_trailing::<Shape>(shape_unit_bytes.as_slice());

  let shape_newtype = Shape::Newtype(7);
  let shape_newtype_bytes = encode(&shape_newtype);
  check_truncations::<Shape>(shape_newtype_bytes.as_slice());
  check_trailing::<Shape>(shape_newtype_bytes.as_slice());

  let shape_tuple = Shape::Tuple(1, 2);
  let shape_tuple_bytes = encode(&shape_tuple);
  check_truncations::<Shape>(shape_tuple_bytes.as_slice());
  check_trailing::<Shape>(shape_tuple_bytes.as_slice());
  check_corruptions::<Shape>(shape_tuple_bytes.as_slice());

  let shape_named = Shape::Named { a: 3, b: true };
  let shape_named_bytes = encode(&shape_named);
  check_truncations::<Shape>(shape_named_bytes.as_slice());
  check_trailing::<Shape>(shape_named_bytes.as_slice());
  check_corruptions::<Shape>(shape_named_bytes.as_slice());

  let mut nested = Vec::<Option<Point>>::new();
  nested.push(Option::Some(Point { x: 4, y: 5 }));
  nested.push(Option::None);
  let nested_bytes = encode(&nested);
  check_truncations::<Vec<Option<Point>>>(nested_bytes.as_slice());
  check_trailing::<Vec<Option<Point>>>(nested_bytes.as_slice());
  check_corruptions::<Vec<Option<Point>>>(nested_bytes.as_slice());

  let array = [1u8, 2u8, 3u8];
  let array_bytes = encode(&array);
  check_truncations::<[u8; 3]>(array_bytes.as_slice());

  let pair = (1i32, true);
  let pair_bytes = encode(&pair);
  check_truncations::<(i32, bool)>(pair_bytes.as_slice());

  let empty = Empty {};
  let empty_bytes = encode(&empty);
  check_truncations::<Empty>(empty_bytes.as_slice());
}

func text_value(value: *str) -> String {
  match String::from_str(value) {
    Result::Ok(text) => text,
    Result::Err(_) => panic("string allocation failed"),
  }
}

@test
func binary_conformance_rejects_unassigned_tags_and_wrong_shapes() {
  let mut index: usize = 0;
  while index < 256usize {
    let tag = index as u8;
    let mut bytes = start_value();
    bytes.push(tag);
    match binary::from_bytes::<()>(bytes.as_slice()) {
      Result::Ok(()) => {
        assert(tag == 0x00u8);
      }
      Result::Err(error) => {
        if is_assigned_tag(tag) {
          assert(error.kind() == ErrorKind::TypeMismatch);
        } else {
          assert(error.kind() == ErrorKind::InvalidTag);
          assert_eq!(error.offset(), 5usize);
        }
      }
    }
    index += 1usize;
  }

  let mut seq_bytes = start_value();
  seq_bytes.push(0x24u8);
  seq_bytes.push(0x00u8);
  let seq_as_map =
    expect_decode_error::<BTreeMap<i32, i32>>(seq_bytes.as_slice());
  assert(seq_as_map.kind() == ErrorKind::TypeMismatch);
  let seq_as_point = expect_decode_error::<Point>(seq_bytes.as_slice());
  assert(seq_as_point.kind() == ErrorKind::TypeMismatch);
  let seq_as_shape = expect_decode_error::<Shape>(seq_bytes.as_slice());
  assert(seq_as_shape.kind() == ErrorKind::TypeMismatch);

  let mut map_bytes = start_value();
  map_bytes.push(0x25u8);
  map_bytes.push(0x00u8);
  let map_as_vec = expect_decode_error::<Vec<i32>>(map_bytes.as_slice());
  assert(map_as_vec.kind() == ErrorKind::TypeMismatch);

  let mut string_bytes = start_value();
  string_bytes.push(0x23u8);
  string_bytes.push(0x00u8);
  let string_as_option =
    expect_decode_error::<Option<i32>>(string_bytes.as_slice());
  assert(string_as_option.kind() == ErrorKind::TypeMismatch);
  let string_as_i32 = expect_decode_error::<i32>(string_bytes.as_slice());
  assert(string_as_i32.kind() == ErrorKind::TypeMismatch);
}

@test
func binary_conformance_varints_are_canonical_in_every_position() {
  let mut seq_overlong = start_value();
  seq_overlong.push(0x24u8);
  seq_overlong.push(0x80u8);
  seq_overlong.push(0x00u8);
  assert(
    expect_decode_error::<Vec<i32>>(seq_overlong.as_slice()).kind()
      == ErrorKind::InvalidVarint,
  );

  let mut seq_overflow = start_value();
  seq_overflow.push(0x24u8);
  let mut count_index: usize = 0;
  while count_index < 9usize {
    seq_overflow.push(0x80u8);
    count_index += 1usize;
  }
  seq_overflow.push(0x02u8);
  assert(
    expect_decode_error::<Vec<i32>>(seq_overflow.as_slice()).kind()
      == ErrorKind::InvalidVarint,
  );

  let mut seq_last_zero = start_value();
  seq_last_zero.push(0x24u8);
  count_index = 0;
  while count_index < 9usize {
    seq_last_zero.push(0x80u8);
    count_index += 1usize;
  }
  seq_last_zero.push(0x00u8);
  assert(
    expect_decode_error::<Vec<i32>>(seq_last_zero.as_slice()).kind()
      == ErrorKind::InvalidVarint,
  );

  let mut seq_max = start_value();
  seq_max.push(0x24u8);
  count_index = 0;
  while count_index < 9usize {
    seq_max.push(0xFFu8);
    count_index += 1usize;
  }
  seq_max.push(0x01u8);
  let max_error = expect_decode_error::<Vec<i32>>(seq_max.as_slice());
  assert(max_error.kind() == ErrorKind::LengthLimit);

  let mut map_overlong = start_value();
  map_overlong.push(0x25u8);
  map_overlong.push(0x81u8);
  map_overlong.push(0x00u8);
  assert(
    expect_decode_error::<BTreeMap<i32, i32>>(map_overlong.as_slice()).kind()
      == ErrorKind::InvalidVarint,
  );

  let mut struct_overlong = start_value();
  struct_overlong.push(0x26u8);
  struct_overlong.push(0x80u8);
  struct_overlong.push(0x00u8);
  assert(
    expect_decode_error::<Point>(struct_overlong.as_slice()).kind()
      == ErrorKind::InvalidVarint,
  );

  let mut name_overlong = start_value();
  name_overlong.push(0x26u8);
  name_overlong.push(0x01u8);
  name_overlong.push(0x80u8);
  name_overlong.push(0x00u8);
  assert(
    expect_decode_error::<Point>(name_overlong.as_slice()).kind()
      == ErrorKind::InvalidVarint,
  );

  let mut variant_overlong = start_value();
  variant_overlong.push(0x27u8);
  variant_overlong.push(0x80u8);
  variant_overlong.push(0x00u8);
  assert(
    expect_decode_error::<Shape>(variant_overlong.as_slice()).kind()
      == ErrorKind::InvalidVarint,
  );

  let mut string_overlong = start_value();
  string_overlong.push(0x23u8);
  string_overlong.push(0x80u8);
  string_overlong.push(0x00u8);
  assert(
    expect_decode_error::<String>(string_overlong.as_slice()).kind()
      == ErrorKind::InvalidVarint,
  );
}

@test
func binary_conformance_rejects_oversized_lengths_and_counts_early() {
  let mut seq_collection = start_value();
  seq_collection.push(0x24u8);
  push_varint(&mut seq_collection, 1_048_577u64);
  let collection_error = expect_decode_error::<Vec<i32>>(seq_collection.as_slice());
  assert(collection_error.kind() == ErrorKind::LengthLimit);

  let mut seq_remaining = start_value();
  seq_remaining.push(0x24u8);
  push_varint(&mut seq_remaining, 1000u64);
  let remaining_error = expect_decode_error::<Vec<i32>>(seq_remaining.as_slice());
  assert(remaining_error.kind() == ErrorKind::LengthLimit);

  let mut map_remaining = start_value();
  map_remaining.push(0x25u8);
  push_varint(&mut map_remaining, 1000u64);
  let map_error =
    expect_decode_error::<BTreeMap<i32, i32>>(map_remaining.as_slice());
  assert(map_error.kind() == ErrorKind::LengthLimit);

  let mut map_pair_remaining = start_value();
  map_pair_remaining.push(0x25u8);
  map_pair_remaining.push(0x02u8);
  map_pair_remaining.push(0x00u8);
  let map_pair_error =
    expect_decode_error::<BTreeMap<i32, i32>>(map_pair_remaining.as_slice());
  assert(map_pair_error.kind() == ErrorKind::LengthLimit);

  let mut struct_remaining = start_value();
  struct_remaining.push(0x26u8);
  push_varint(&mut struct_remaining, 1000u64);
  let struct_error = expect_decode_error::<Point>(struct_remaining.as_slice());
  assert(struct_error.kind() == ErrorKind::LengthLimit);

  let mut string_limit = start_value();
  string_limit.push(0x23u8);
  push_varint(&mut string_limit, 67_108_865u64);
  let string_limit_error =
    expect_decode_error::<String>(string_limit.as_slice());
  assert(string_limit_error.kind() == ErrorKind::LengthLimit);

  let mut string_remaining = start_value();
  string_remaining.push(0x23u8);
  push_varint(&mut string_remaining, 1_000_000u64);
  let string_remaining_error =
    expect_decode_error::<String>(string_remaining.as_slice());
  assert(string_remaining_error.kind() == ErrorKind::UnexpectedEnd);

  let mut field_name_limit = start_value();
  field_name_limit.push(0x26u8);
  field_name_limit.push(0x01u8);
  push_varint(&mut field_name_limit, 67_108_865u64);
  let field_name_error =
    expect_decode_error::<Point>(field_name_limit.as_slice());
  assert(field_name_error.kind() == ErrorKind::LengthLimit);

  let mut variant_name_limit = start_value();
  variant_name_limit.push(0x27u8);
  push_varint(&mut variant_name_limit, 67_108_865u64);
  let variant_name_error =
    expect_decode_error::<Shape>(variant_name_limit.as_slice());
  assert(variant_name_error.kind() == ErrorKind::LengthLimit);

  let mut seq_custom = start_value();
  seq_custom.push(0x24u8);
  seq_custom.push(0x02u8);
  push_i32(&mut seq_custom, 1);
  push_i32(&mut seq_custom, 2);
  let custom = custom_limits(8usize, 1usize, 64usize, 64usize);
  let custom_error =
    expect_decode_error_with::<Vec<i32>>(seq_custom.as_slice(), custom);
  assert(custom_error.kind() == ErrorKind::LengthLimit);

  let mut string_max = start_value();
  string_max.push(0x23u8);
  push_varint(&mut string_max, u64::MAX);
  let string_max_error = expect_decode_error::<String>(string_max.as_slice());
  assert(string_max_error.kind() == ErrorKind::LengthLimit);

  let mut count_max = start_value();
  count_max.push(0x24u8);
  push_varint(&mut count_max, u64::MAX);
  let count_max_error = expect_decode_error::<Vec<i32>>(count_max.as_slice());
  assert(count_max_error.kind() == ErrorKind::LengthLimit);
}

@test
func binary_conformance_rejects_invalid_scalars_and_utf8_in_all_positions() {
  let mut bad_bool = start_value();
  bad_bool.push(0x01u8);
  bad_bool.push(0x02u8);
  let bool_error = expect_decode_error::<bool>(bad_bool.as_slice());
  assert(bool_error.kind() == ErrorKind::InvalidBool);
  assert_eq!(bool_error.offset(), 6usize);

  let mut surrogate = start_value();
  surrogate.push(0x22u8);
  surrogate.push(0x00u8);
  surrogate.push(0xD8u8);
  surrogate.push(0x00u8);
  surrogate.push(0x00u8);
  let surrogate_error = expect_decode_error::<char>(surrogate.as_slice());
  assert(surrogate_error.kind() == ErrorKind::InvalidChar);

  let mut out_of_range = start_value();
  out_of_range.push(0x22u8);
  out_of_range.push(0x00u8);
  out_of_range.push(0x00u8);
  out_of_range.push(0x11u8);
  out_of_range.push(0x00u8);
  let range_error = expect_decode_error::<char>(out_of_range.as_slice());
  assert(range_error.kind() == ErrorKind::InvalidChar);

  let mut bad_utf8 = start_value();
  bad_utf8.push(0x23u8);
  bad_utf8.push(0x02u8);
  bad_utf8.push(0x61u8);
  bad_utf8.push(0xFFu8);
  let utf8_error = expect_decode_error::<String>(bad_utf8.as_slice());
  assert(utf8_error.kind() == ErrorKind::InvalidUtf8);
  assert_eq!(utf8_error.offset(), 8usize);

  let mut overlong_utf8 = start_value();
  overlong_utf8.push(0x23u8);
  overlong_utf8.push(0x02u8);
  overlong_utf8.push(0xC0u8);
  overlong_utf8.push(0x80u8);
  let overlong_error = expect_decode_error::<String>(overlong_utf8.as_slice());
  assert(overlong_error.kind() == ErrorKind::InvalidUtf8);
  assert_eq!(overlong_error.offset(), 7usize);

  let mut field_utf8 = start_value();
  field_utf8.push(0x26u8);
  field_utf8.push(0x01u8);
  field_utf8.push(0x01u8);
  field_utf8.push(0xFFu8);
  let field_error = expect_decode_error::<Point>(field_utf8.as_slice());
  assert(field_error.kind() == ErrorKind::InvalidUtf8);

  let mut variant_utf8 = start_value();
  variant_utf8.push(0x27u8);
  variant_utf8.push(0x01u8);
  variant_utf8.push(0xFFu8);
  let variant_error = expect_decode_error::<Shape>(variant_utf8.as_slice());
  assert(variant_error.kind() == ErrorKind::InvalidUtf8);
}

@test
func binary_conformance_skips_unknown_fields_with_full_validation() {
  let mut valid_extra = Vec::<u8>::new();
  valid_extra.push(0x24u8);
  valid_extra.push(0x02u8);
  push_i32(&mut valid_extra, 1);
  valid_extra.push(0x25u8);
  valid_extra.push(0x01u8);
  push_text_payload(&mut valid_extra, "key");
  valid_extra.push(0x03u8);
  push_variant_header(&mut valid_extra, "Leaf");
  valid_extra.push(0x00u8);
  let complete_bytes = point_with_extra(valid_extra.as_slice());
  let skipped = decode::<Point>(complete_bytes.as_slice());
  assert(skipped.x == 1);
  assert(skipped.y == 2);

  let mut invalid_tag = Vec::<u8>::new();
  invalid_tag.push(0x04u8);
  let invalid_tag_bytes = point_with_extra_tail(invalid_tag.as_slice());
  let tag_error = expect_decode_error::<Point>(invalid_tag_bytes.as_slice());
  assert(tag_error.kind() == ErrorKind::InvalidTag);
  assert_path(&tag_error, ".extra");

  let mut bad_bool = Vec::<u8>::new();
  bad_bool.push(0x01u8);
  bad_bool.push(0x02u8);
  let bad_bool_bytes = point_with_extra_tail(bad_bool.as_slice());
  let bool_error = expect_decode_error::<Point>(bad_bool_bytes.as_slice());
  assert(bool_error.kind() == ErrorKind::InvalidBool);
  assert_path(&bool_error, ".extra");

  let mut bad_char = Vec::<u8>::new();
  bad_char.push(0x22u8);
  bad_char.push(0x00u8);
  bad_char.push(0xD8u8);
  bad_char.push(0x00u8);
  bad_char.push(0x00u8);
  let bad_char_bytes = point_with_extra_tail(bad_char.as_slice());
  let char_error = expect_decode_error::<Point>(bad_char_bytes.as_slice());
  assert(char_error.kind() == ErrorKind::InvalidChar);
  assert_path(&char_error, ".extra");

  let mut bad_utf8 = Vec::<u8>::new();
  bad_utf8.push(0x23u8);
  bad_utf8.push(0x01u8);
  bad_utf8.push(0xFFu8);
  let bad_utf8_bytes = point_with_extra_tail(bad_utf8.as_slice());
  let utf8_error = expect_decode_error::<Point>(bad_utf8_bytes.as_slice());
  assert(utf8_error.kind() == ErrorKind::InvalidUtf8);
  assert_path(&utf8_error, ".extra");

  let mut truncated_bool = Vec::<u8>::new();
  truncated_bool.push(0x01u8);
  let truncated_bool_bytes = point_with_extra_tail(truncated_bool.as_slice());
  let truncated_bool_error =
    expect_decode_error::<Point>(truncated_bool_bytes.as_slice());
  assert(truncated_bool_error.kind() == ErrorKind::UnexpectedEnd);
  assert_path(&truncated_bool_error, ".extra");

  let mut truncated_string = Vec::<u8>::new();
  truncated_string.push(0x23u8);
  truncated_string.push(0x02u8);
  truncated_string.push(0x61u8);
  let truncated_string_bytes = point_with_extra_tail(truncated_string.as_slice());
  let truncated_string_error =
    expect_decode_error::<Point>(truncated_string_bytes.as_slice());
  assert(truncated_string_error.kind() == ErrorKind::UnexpectedEnd);
  assert_path(&truncated_string_error, ".extra");

  let mut overlong_count = Vec::<u8>::new();
  overlong_count.push(0x24u8);
  overlong_count.push(0x80u8);
  overlong_count.push(0x00u8);
  let overlong_bytes = point_with_extra_tail(overlong_count.as_slice());
  let overlong_error = expect_decode_error::<Point>(overlong_bytes.as_slice());
  assert(overlong_error.kind() == ErrorKind::InvalidVarint);
  assert_path(&overlong_error, ".extra");

  let mut remaining_count = Vec::<u8>::new();
  remaining_count.push(0x24u8);
  remaining_count.push(0x03u8);
  let remaining_bytes = point_with_extra_tail(remaining_count.as_slice());
  let remaining_error = expect_decode_error::<Point>(remaining_bytes.as_slice());
  assert(remaining_error.kind() == ErrorKind::LengthLimit);
  assert_path(&remaining_error, ".extra");

  let mut nested_struct_utf8 = Vec::<u8>::new();
  nested_struct_utf8.push(0x26u8);
  nested_struct_utf8.push(0x01u8);
  nested_struct_utf8.push(0x01u8);
  nested_struct_utf8.push(0xFFu8);
  nested_struct_utf8.push(0x00u8);
  let nested_struct_bytes = point_with_extra_tail(nested_struct_utf8.as_slice());
  let nested_struct_error =
    expect_decode_error::<Point>(nested_struct_bytes.as_slice());
  assert(nested_struct_error.kind() == ErrorKind::InvalidUtf8);
  assert_path(&nested_struct_error, ".extra");

  let mut nested_variant_truncated = Vec::<u8>::new();
  push_variant_header(&mut nested_variant_truncated, "X");
  let nested_variant_bytes =
    point_with_extra_tail(nested_variant_truncated.as_slice());
  let nested_variant_error =
    expect_decode_error::<Point>(nested_variant_bytes.as_slice());
  assert(nested_variant_error.kind() == ErrorKind::UnexpectedEnd);
  assert_path(&nested_variant_error, ".extra::X");
}

@test
func binary_conformance_rejects_duplicate_keys_and_fields() {
  let mut duplicate_map = start_value();
  duplicate_map.push(0x25u8);
  duplicate_map.push(0x02u8);
  push_i32(&mut duplicate_map, 1);
  push_i32(&mut duplicate_map, 10);
  push_i32(&mut duplicate_map, 1);
  push_i32(&mut duplicate_map, 20);
  let map_error =
    expect_decode_error::<BTreeMap<i32, i32>>(duplicate_map.as_slice());
  assert(map_error.kind() == ErrorKind::DuplicateKey);
  assert_path(&map_error, "[1].key");
  assert_message(&map_error, "duplicate map key");

  let duplicate_point_bytes = point_duplicate();
  let field_error = expect_decode_error::<Point>(duplicate_point_bytes.as_slice());
  assert(field_error.kind() == ErrorKind::DuplicateField);
  assert_path(&field_error, ".x");

  let mut duplicate_after_extra = start_value();
  duplicate_after_extra.push(0x26u8);
  duplicate_after_extra.push(0x04u8);
  push_field_i32(&mut duplicate_after_extra, "x", 1);
  push_name(&mut duplicate_after_extra, "extra");
  push_bool(&mut duplicate_after_extra, true);
  push_field_i32(&mut duplicate_after_extra, "x", 2);
  push_field_i32(&mut duplicate_after_extra, "y", 3);
  let after_extra_error =
    expect_decode_error::<Point>(duplicate_after_extra.as_slice());
  assert(after_extra_error.kind() == ErrorKind::DuplicateField);
  assert_path(&after_extra_error, ".x");
}

@test
func binary_conformance_handles_nesting_and_depth_attacks() {
  let deep_payload = nest_payload(80usize);
  let deep_nest = value_payload(deep_payload.as_slice());
  let nest_error = expect_decode_error::<Nest>(deep_nest.as_slice());
  assert(nest_error.kind() == ErrorKind::DepthLimit);

  let deep_skip_payload = nested_sequence_payload(200usize);
  let deep_skip = point_with_extra_tail(deep_skip_payload.as_slice());
  let skip_error = expect_decode_error::<Point>(deep_skip.as_slice());
  assert(skip_error.kind() == ErrorKind::DepthLimit);

  let shallow_payload = nest_payload(2usize);
  let shallow = value_payload(shallow_payload.as_slice());
  let decoded = decode::<Nest>(shallow.as_slice());
  match decoded {
    Nest::Seq(children) => assert_eq!(children.len(), 1usize),
    Nest::Leaf => panic("expected a Seq"),
  }
}

@test
func binary_conformance_limit_boundaries_hold_for_containers() {
  let mut vector = Vec::<i32>::new();
  vector.push(1);
  vector.push(2);
  let collection_two = custom_limits(8usize, 2usize, 64usize, 64usize);
  let collection_one = custom_limits(8usize, 1usize, 64usize, 64usize);
  let encoded = encode_with(&vector, collection_two);
  let decoded = decode_with::<Vec<i32>>(encoded.as_slice(), collection_two);
  assert_eq!(decoded.len(), 2usize);
  let encode_over = expect_encode_error_with(&vector, collection_one);
  assert(encode_over.kind() == ErrorKind::LengthLimit);
  let decode_over =
    expect_decode_error_with::<Vec<i32>>(encoded.as_slice(), collection_one);
  assert(decode_over.kind() == ErrorKind::LengthLimit);

  let point = Point { x: 1, y: 2 };
  let point_two = custom_limits(8usize, 2usize, 64usize, 64usize);
  let point_one = custom_limits(8usize, 1usize, 64usize, 64usize);
  let point_encoded = encode_with(&point, point_two);
  let point_decoded = decode_with::<Point>(point_encoded.as_slice(), point_two);
  assert(point_decoded.x == 1);
  assert(point_decoded.y == 2);
  assert(
    expect_encode_error_with(&point, point_one).kind() == ErrorKind::LengthLimit,
  );
  assert(
    expect_decode_error_with::<Point>(point_encoded.as_slice(), point_one).kind()
      == ErrorKind::LengthLimit,
  );

  let text = "abc";
  let string_three = custom_limits(8usize, 8usize, 3usize, 64usize);
  let string_two = custom_limits(8usize, 8usize, 2usize, 64usize);
  let text_encoded = encode_with(&text, string_three);
  let text_decoded = decode_with::<String>(text_encoded.as_slice(), string_three);
  assert_eq!(text_decoded.as_str(), "abc");
  assert(
    expect_encode_error_with(&text, string_two).kind() == ErrorKind::LengthLimit,
  );
  assert(
    expect_decode_error_with::<String>(text_encoded.as_slice(), string_two).kind()
      == ErrorKind::LengthLimit,
  );

  let unit_value = Shape::Unit;
  let variant_four = custom_limits(8usize, 8usize, 4usize, 64usize);
  let variant_three = custom_limits(8usize, 8usize, 3usize, 64usize);
  let unit_encoded = encode_with(&unit_value, variant_four);
  let unit_decoded = decode_with::<Shape>(unit_encoded.as_slice(), variant_four);
  let _ = unit_decoded;
  assert(
    expect_encode_error_with(&unit_value, variant_three).kind()
      == ErrorKind::LengthLimit,
  );
  assert(
    expect_decode_error_with::<Shape>(unit_encoded.as_slice(), variant_three).kind()
      == ErrorKind::LengthLimit,
  );

  let empty = Empty {};
  let empty_limits = custom_limits(0usize, 0usize, 0usize, 0usize);
  let empty_encoded = encode_with(&empty, custom_limits(1usize, 0usize, 0usize, 0usize));
  let empty_decoded =
    decode_with::<Empty>(empty_encoded.as_slice(), custom_limits(1usize, 0usize, 0usize, 0usize));
  let _ = empty_decoded;
  assert(
    expect_encode_error_with(&empty, empty_limits).kind() == ErrorKind::DepthLimit,
  );

  let scalar = 7i32;
  let zero_depth = custom_limits(0usize, 0usize, 0usize, 0usize);
  let scalar_encoded = encode_with(&scalar, zero_depth);
  let scalar_decoded = decode_with::<i32>(scalar_encoded.as_slice(), zero_depth);
  assert_eq!(scalar_decoded, 7i32);

  let none: Option<i32> = Option::None;
  let depth_one = custom_limits(1usize, 8usize, 64usize, 64usize);
  let depth_zero = custom_limits(0usize, 8usize, 64usize, 64usize);
  let none_encoded = encode_with(&none, depth_one);
  let none_decoded = decode_with::<Option<i32>>(none_encoded.as_slice(), depth_one);
  match none_decoded {
    Option::None => {}
    Option::Some(_) => panic("expected None"),
  }
  assert(
    expect_encode_error_with(&none, depth_zero).kind() == ErrorKind::DepthLimit,
  );
  assert(
    expect_decode_error_with::<Option<i32>>(none_encoded.as_slice(), depth_zero).kind()
      == ErrorKind::DepthLimit,
  );

  let nested_array = [[1i32]];
  let depth_two = custom_limits(2usize, 8usize, 64usize, 64usize);
  let nested_encoded = encode_with(&nested_array, depth_two);
  let nested_decoded =
    decode_with::<[[i32; 1]; 1]>(nested_encoded.as_slice(), depth_two);
  assert(nested_decoded[0][0] == 1);
  let depth_one = custom_limits(1usize, 8usize, 64usize, 64usize);
  assert(
    expect_encode_error_with(&nested_array, depth_one).kind()
      == ErrorKind::DepthLimit,
  );
  assert(
    expect_decode_error_with::<[[i32; 1]; 1]>(nested_encoded.as_slice(), depth_one).kind()
      == ErrorKind::DepthLimit,
  );

  let tuple_variant = Shape::Tuple(1, 2);
  let variant_depth_one = custom_limits(1usize, 8usize, 64usize, 64usize);
  let variant_depth_two = custom_limits(2usize, 8usize, 64usize, 64usize);
  let tuple_encoded = encode_with(&tuple_variant, variant_depth_two);
  let tuple_decoded =
    decode_with::<Shape>(tuple_encoded.as_slice(), variant_depth_two);
  match tuple_decoded {
    Shape::Tuple(first, second) => {
      assert(first == 1);
      assert(second == 2);
    }
    _ => panic("expected the tuple variant"),
  }
  assert(
    expect_encode_error_with(&tuple_variant, variant_depth_one).kind()
      == ErrorKind::DepthLimit,
  );
  assert(
    expect_decode_error_with::<Shape>(tuple_encoded.as_slice(), variant_depth_one).kind()
      == ErrorKind::DepthLimit,
  );
}
