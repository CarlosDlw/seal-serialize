// Integration tests for binary containers, framing, built-in container
// implementations, manual struct and enum traits, derived helper behavior,
// skip validation, and malformed input diagnostics.

use seal_serialize::Decoder;
use seal_serialize::Deserialize;
use seal_serialize::Error;
use seal_serialize::ErrorKind;
use seal_serialize::Limits;
use seal_serialize::Serialize;
use seal_serialize::Serializer;
use seal_serialize::VariantShape;
use seal_serialize::binary;
use std::btreemap::BTreeMap;
use std::btreeset::BTreeSet;
use std::hashmap::HashMap;
use std::hashset::HashSet;
use std::option::Option;
use std::result::Result;
use std::string::String;
use std::vec::Vec;

struct Point {
  x: i32,
  y: i32,
}

impl Serialize for Point {
  func serialize<S: Serializer>(self: *Point, serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_struct("Point", 2usize)?;
    serializer.serialize_struct_field("x")?;
    serializer.serialize_i32((*self).x)?;
    serializer.serialize_struct_field("y")?;
    serializer.serialize_i32((*self).y)?;
    serializer.serialize_struct_end()
  }
}

impl Deserialize for Point {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<Point, Error> {
    decoder.begin_struct("Point", 2usize)?;
    let mut x: Option<i32> = Option::None;
    let mut y: Option<i32> = Option::None;
    while decoder.struct_next_field()? {
      let field = decoder.struct_field_name()?;
      if field.name() == "x" {
        if x.is_some() {
          return Result::Err(decoder.duplicate_field("Point", "x"));
        }
        x = Option::Some(<i32 as Deserialize>::deserialize(decoder)?);
      } else if field.name() == "y" {
        if y.is_some() {
          return Result::Err(decoder.duplicate_field("Point", "y"));
        }
        y = Option::Some(<i32 as Deserialize>::deserialize(decoder)?);
      } else {
        decoder.skip_value()?;
      }
    }
    decoder.end_struct()?;
    let x_value = match x {
      Option::Some(value) => value,
      Option::None => return Result::Err(decoder.missing_field("Point", "x")),
    };
    let y_value = match y {
      Option::Some(value) => value,
      Option::None => return Result::Err(decoder.missing_field("Point", "y")),
    };
    Result::Ok(Point {
      x: x_value,
      y: y_value,
    })
  }
}

struct Strict {
  required: i32,
}

impl Serialize for Strict {
  func serialize<S: Serializer>(self: *Strict, serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_struct("Strict", 1usize)?;
    serializer.serialize_struct_field("required")?;
    serializer.serialize_i32((*self).required)?;
    serializer.serialize_struct_end()
  }
}

impl Deserialize for Strict {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<Strict, Error> {
    decoder.begin_struct("Strict", 1usize)?;
    let mut required: Option<i32> = Option::None;
    while decoder.struct_next_field()? {
      let field = decoder.struct_field_name()?;
      if field.name() == "required" {
        if required.is_some() {
          return Result::Err(decoder.duplicate_field("Strict", "required"));
        }
        required = Option::Some(<i32 as Deserialize>::deserialize(decoder)?);
      } else {
        return Result::Err(decoder.unknown_field("Strict", &field));
      }
    }
    decoder.end_struct()?;
    match required {
      Option::Some(value) => Result::Ok(Strict { required: value }),
      Option::None => Result::Err(decoder.missing_field("Strict", "required")),
    }
  }
}

struct Marker {}

impl Serialize for Marker {
  func serialize<S: Serializer>(self: *Marker, serializer: *mut S) -> Result<(), Error> {
    let _ = self;
    serializer.serialize_unit()
  }
}

impl Deserialize for Marker {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<Marker, Error> {
    decoder.decode_unit()?;
    Result::Ok(Marker {})
  }
}

struct Empty {}

impl Serialize for Empty {
  func serialize<S: Serializer>(self: *Empty, serializer: *mut S) -> Result<(), Error> {
    let _ = self;
    serializer.serialize_struct("Empty", 0usize)?;
    serializer.serialize_struct_end()
  }
}

impl Deserialize for Empty {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<Empty, Error> {
    decoder.begin_struct("Empty", 0usize)?;
    while decoder.struct_next_field()? {
      let _ = decoder.struct_field_name()?;
      decoder.skip_value()?;
    }
    decoder.end_struct()?;
    Result::Ok(Empty {})
  }
}

enum Shape {
  Unit,
  Newtype(i32),
  Tuple(i32, i32),
  Named { a: i32, b: bool },
}

impl Serialize for Shape {
  func serialize<S: Serializer>(self: *Shape, serializer: *mut S) -> Result<(), Error> {
    match self {
      Shape::Unit => {
        serializer.serialize_variant("Shape", "Unit", VariantShape::Unit, 0usize)?;
        serializer.serialize_variant_end()
      }
      Shape::Newtype(value) => {
        serializer.serialize_variant("Shape", "Newtype", VariantShape::Newtype, 1usize)?;
        serializer.serialize_i32(value)?;
        serializer.serialize_variant_end()
      }
      Shape::Tuple(first, second) => {
        serializer.serialize_variant("Shape", "Tuple", VariantShape::Tuple, 2usize)?;
        serializer.serialize_i32(first)?;
        serializer.serialize_i32(second)?;
        serializer.serialize_variant_end()
      }
      Shape::Named { a, b } => {
        serializer.serialize_variant("Shape", "Named", VariantShape::Struct, 2usize)?;
        serializer.serialize_struct_field("a")?;
        serializer.serialize_i32(a)?;
        serializer.serialize_struct_field("b")?;
        serializer.serialize_bool(b)?;
        serializer.serialize_variant_end()
      }
    }
  }
}

impl Deserialize for Shape {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<Shape, Error> {
    let variant = decoder.begin_variant("Shape")?;
    if variant.as_str() == "Unit" {
      decoder.variant_shape(VariantShape::Unit, 0usize)?;
      decoder.end_variant()?;
      return Result::Ok(Shape::Unit);
    }
    if variant.as_str() == "Newtype" {
      decoder.variant_shape(VariantShape::Newtype, 1usize)?;
      let value = <i32 as Deserialize>::deserialize(decoder)?;
      decoder.end_variant()?;
      return Result::Ok(Shape::Newtype(value));
    }
    if variant.as_str() == "Tuple" {
      decoder.variant_shape(VariantShape::Tuple, 2usize)?;
      if !decoder.seq_has_next()? {
        return Result::Err(decoder.error(
          ErrorKind::Syntax,
          "tuple variant has too few elements",
        ));
      }
      let first = <i32 as Deserialize>::deserialize(decoder)?;
      if !decoder.seq_has_next()? {
        return Result::Err(decoder.error(
          ErrorKind::Syntax,
          "tuple variant has too few elements",
        ));
      }
      let second = <i32 as Deserialize>::deserialize(decoder)?;
      if decoder.seq_has_next()? {
        return Result::Err(decoder.error(
          ErrorKind::Syntax,
          "tuple variant has too many elements",
        ));
      }
      decoder.end_seq()?;
      decoder.end_variant()?;
      return Result::Ok(Shape::Tuple(first, second));
    }
    if variant.as_str() == "Named" {
      decoder.variant_shape(VariantShape::Struct, 2usize)?;
      let mut a: Option<i32> = Option::None;
      let mut b: Option<bool> = Option::None;
      while decoder.struct_next_field()? {
        let field = decoder.struct_field_name()?;
        if field.name() == "a" {
          if a.is_some() {
            return Result::Err(decoder.duplicate_field("Shape::Named", "a"));
          }
          a = Option::Some(<i32 as Deserialize>::deserialize(decoder)?);
        } else if field.name() == "b" {
          if b.is_some() {
            return Result::Err(decoder.duplicate_field("Shape::Named", "b"));
          }
          b = Option::Some(<bool as Deserialize>::deserialize(decoder)?);
        } else {
          decoder.skip_value()?;
        }
      }
      decoder.end_struct()?;
      decoder.end_variant()?;
      let a_value = match a {
        Option::Some(value) => value,
        Option::None => return Result::Err(decoder.missing_field("Shape::Named", "a")),
      };
      let b_value = match b {
        Option::Some(value) => value,
        Option::None => return Result::Err(decoder.missing_field("Shape::Named", "b")),
      };
      return Result::Ok(Shape::Named {
        a: a_value,
        b: b_value,
      });
    }
    Result::Err(decoder.unknown_variant("Shape", variant.as_str()))
  }
}

struct DynamicSeq {
  first: i32,
  second: i32,
}

impl Serialize for DynamicSeq {
  func serialize<S: Serializer>(
    self: *DynamicSeq,
    serializer: *mut S,
  ) -> Result<(), Error> {
    serializer.serialize_seq(Option::None)?;
    serializer.serialize_i32((*self).first)?;
    serializer.serialize_i32((*self).second)?;
    serializer.serialize_seq_end()
  }
}

struct DynamicMap {
  first_key: i32,
  first_value: i32,
  second_key: i32,
  second_value: i32,
}

impl Serialize for DynamicMap {
  func serialize<S: Serializer>(
    self: *DynamicMap,
    serializer: *mut S,
  ) -> Result<(), Error> {
    serializer.serialize_map(Option::None)?;
    serializer.serialize_i32((*self).first_key)?;
    serializer.serialize_i32((*self).first_value)?;
    serializer.serialize_i32((*self).second_key)?;
    serializer.serialize_i32((*self).second_value)?;
    serializer.serialize_map_end()
  }
}

struct MismatchedSeq {}

impl Serialize for MismatchedSeq {
  func serialize<S: Serializer>(
    self: *MismatchedSeq,
    serializer: *mut S,
  ) -> Result<(), Error> {
    let _ = self;
    serializer.serialize_seq(Option::Some(2usize))?;
    serializer.serialize_i32(1)?;
    serializer.serialize_seq_end()
  }
}

@derive(Default, Serialize, Deserialize)
@rename_all("snake_case")
struct BinaryRecord {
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
}

@derive(Serialize, Deserialize)
@deny_unknown_fields
struct BinaryStrict {
  required: i32,
  @default_value
  optional: i32,
}

@derive(Serialize, Deserialize)
@rename_all("snake_case")
enum BinaryEvent {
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
    @alias("label")
    title: String,
    @default_value
    note: String,
  },
}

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

func encode_copy<T: Serialize + Copy>(value: T) -> Vec<u8> {
  let local = value;
  encode(&local)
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

func assert_bytes<const N: usize>(actual: *[u8], expected: [u8; N]) {
  let expected_len: usize = N;
  assert(actual.len() == expected_len);
  let mut index: usize = 0;
  while index < expected_len {
    assert(actual[index] == expected[index]);
    index += 1usize;
  }
}

func assert_encoded<T: Serialize + Copy, const N: usize>(
  value: T,
  expected: [u8; N],
) {
  let bytes = encode_copy(value);
  assert_bytes(bytes.as_slice(), expected);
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
) -> Limits {
  let mut limits = Limits::new();
  limits.max_depth = max_depth;
  limits.max_collection = max_collection;
  limits.max_string_bytes = max_string_bytes;
  limits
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

func push_u8(out: *mut Vec<u8>, value: u8) {
  (*out).push(value);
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

func push_name(out: *mut Vec<u8>, name: *str) {
  let bytes = name.as_bytes();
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

func push_encoded_payload(out: *mut Vec<u8>, encoded: *[u8]) {
  (*out).extend_from_slice(&encoded[5usize..]);
}

@test
func binary_container_wire_layout_is_canonical() {
  let header = start_value();
  assert_bytes(header.as_slice(), [0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8]);

  let unit_value = Marker {};
  let marker_bytes = encode(&unit_value);
  assert_bytes(
    marker_bytes.as_slice(),
    [0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x00u8],
  );

  let empty_value = Empty {};
  let empty_bytes = encode(&empty_value);
  assert_bytes(
    empty_bytes.as_slice(),
    [0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x26u8, 0x00u8],
  );

  let empty_vector = Vec::<i32>::new();
  let empty_vector_bytes = encode(&empty_vector);
  assert_bytes(
    empty_vector_bytes.as_slice(),
    [0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x24u8, 0x00u8],
  );

  let mut vector = Vec::<i32>::new();
  vector.push(1);
  vector.push(2);
  let vector_bytes = encode(&vector);
  assert_bytes(
    vector_bytes.as_slice(),
    [
      0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x24u8, 0x02u8,
      0x12u8, 0x01u8, 0x00u8, 0x00u8, 0x00u8,
      0x12u8, 0x02u8, 0x00u8, 0x00u8, 0x00u8,
    ],
  );

  let tuple = (1i32, true);
  let tuple_bytes = encode_copy(tuple);
  assert_bytes(
    tuple_bytes.as_slice(),
    [
      0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x24u8, 0x02u8,
      0x12u8, 0x01u8, 0x00u8, 0x00u8, 0x00u8, 0x01u8, 0x01u8,
    ],
  );

  let array = [7i32];
  let array_bytes = encode(&array);
  assert_bytes(
    array_bytes.as_slice(),
    [
      0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x24u8, 0x01u8,
      0x12u8, 0x07u8, 0x00u8, 0x00u8, 0x00u8,
    ],
  );

  let mut map = BTreeMap::<i32, i32>::new();
  map.insert(1, 2);
  let map_bytes = encode(&map);
  assert_bytes(
    map_bytes.as_slice(),
    [
      0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x25u8, 0x01u8,
      0x12u8, 0x01u8, 0x00u8, 0x00u8, 0x00u8,
      0x12u8, 0x02u8, 0x00u8, 0x00u8, 0x00u8,
    ],
  );

  let empty_map = BTreeMap::<i32, i32>::new();
  let empty_map_bytes = encode(&empty_map);
  assert_bytes(
    empty_map_bytes.as_slice(),
    [0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x25u8, 0x00u8],
  );

  let point = Point { x: 3, y: 4 };
  let point_bytes = encode(&point);
  assert_bytes(
    point_bytes.as_slice(),
    [
      0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x26u8, 0x02u8,
      0x01u8, 0x78u8, 0x12u8, 0x03u8, 0x00u8, 0x00u8, 0x00u8,
      0x01u8, 0x79u8, 0x12u8, 0x04u8, 0x00u8, 0x00u8, 0x00u8,
    ],
  );

  let unit_variant = Shape::Unit;
  let unit_variant_bytes = encode(&unit_variant);
  assert_bytes(
    unit_variant_bytes.as_slice(),
    [
      0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x27u8, 0x04u8,
      0x55u8, 0x6Eu8, 0x69u8, 0x74u8, 0x00u8,
    ],
  );

  let newtype_variant = Shape::Newtype(7);
  let newtype_bytes = encode(&newtype_variant);
  assert_bytes(
    newtype_bytes.as_slice(),
    [
      0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x27u8, 0x07u8,
      0x4Eu8, 0x65u8, 0x77u8, 0x74u8, 0x79u8, 0x70u8, 0x65u8,
      0x12u8, 0x07u8, 0x00u8, 0x00u8, 0x00u8,
    ],
  );

  let tuple_variant = Shape::Tuple(1, 2);
  let tuple_variant_bytes = encode(&tuple_variant);
  assert_bytes(
    tuple_variant_bytes.as_slice(),
    [
      0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x27u8, 0x05u8,
      0x54u8, 0x75u8, 0x70u8, 0x6Cu8, 0x65u8, 0x24u8, 0x02u8,
      0x12u8, 0x01u8, 0x00u8, 0x00u8, 0x00u8,
      0x12u8, 0x02u8, 0x00u8, 0x00u8, 0x00u8,
    ],
  );

  let named_variant = Shape::Named { a: 3, b: true };
  let named_variant_bytes = encode(&named_variant);
  assert_bytes(
    named_variant_bytes.as_slice(),
    [
      0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x27u8, 0x05u8,
      0x4Eu8, 0x61u8, 0x6Du8, 0x65u8, 0x64u8, 0x26u8, 0x02u8,
      0x01u8, 0x61u8, 0x12u8, 0x03u8, 0x00u8, 0x00u8, 0x00u8,
      0x01u8, 0x62u8, 0x01u8, 0x01u8,
    ],
  );
}

@test
func binary_sequences_tuples_arrays_and_vectors_roundtrip() {
  let single = (9i32,);
  let single_bytes = encode_copy(single);
  let single_back: (i32,) = decode(single_bytes.as_slice());
  assert(single_back.0 == 9);

  let triple = (1i32, 2i32, 3i32);
  let triple_bytes = encode(&triple);
  let triple_back: (i32, i32, i32) = decode(triple_bytes.as_slice());
  assert(triple_back.0 == 1);
  assert(triple_back.1 == 2);
  assert(triple_back.2 == 3);

  let wide = (
    1i32, 2i32, 3i32, 4i32, 5i32, 6i32, 7i32, 8i32,
    9i32, 10i32, 11i32, 12i32, 13i32, 14i32, 15i32, 16i32,
  );
  let wide_bytes = encode_copy(wide);
  let wide_back: (i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32) =
    decode(wide_bytes.as_slice());
  assert(wide_back.0 == 1);
  assert(wide_back.15 == 16);

  let array = [1i32, 2i32, 3i32];
  let array_bytes = encode(&array);
  let array_back: [i32; 3] = decode(array_bytes.as_slice());
  assert(array_back[0] == 1);
  assert(array_back[2] == 3);

  let mut vector = Vec::<i32>::new();
  vector.push(0);
  vector.push(1);
  vector.push(2);
  let vector_bytes = encode(&vector);
  let vector_back: Vec<i32> = decode(vector_bytes.as_slice());
  assert_eq!(vector_back.len(), 3usize);
  assert(vector_back[0] == 0);
  assert(vector_back[2] == 2);

  let slice_bytes = encode(vector.as_slice());
  let slice_back: Vec<i32> = decode(slice_bytes.as_slice());
  assert_eq!(slice_back.len(), 3usize);

  let mut nested = Vec::<Vec<Option<i32>>>::new();
  let mut first_inner = Vec::<Option<i32>>::new();
  first_inner.push(Option::Some(1));
  first_inner.push(Option::None);
  let mut second_inner = Vec::<Option<i32>>::new();
  second_inner.push(Option::Some(7));
  nested.push(first_inner);
  nested.push(second_inner);
  let nested_bytes = encode(&nested);
  let nested_back: Vec<Vec<Option<i32>>> = decode(nested_bytes.as_slice());
  assert_eq!(nested_back.len(), 2usize);
  assert_eq!(nested_back[0].len(), 2usize);
  match nested_back[0][1] {
    Option::None => {}
    Option::Some(_) => panic("expected None"),
  }
  match nested_back[1][0] {
    Option::Some(value) => assert(value == 7),
    Option::None => panic("expected Some(7)"),
  }

  let ok_value: Result<i32, String> = Result::Ok(7);
  let ok_bytes = encode(&ok_value);
  let ok_back: Result<i32, String> = decode(ok_bytes.as_slice());
  match ok_back {
    Result::Ok(value) => assert(value == 7),
    Result::Err(_) => panic("expected Ok"),
  }
}

@test
func binary_dynamic_containers_patch_canonical_counts() {
  let dynamic_seq = DynamicSeq {
    first: 1,
    second: 2,
  };
  let dynamic_seq_bytes = encode(&dynamic_seq);
  assert_bytes(
    dynamic_seq_bytes.as_slice(),
    [
      0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x24u8, 0x02u8,
      0x12u8, 0x01u8, 0x00u8, 0x00u8, 0x00u8,
      0x12u8, 0x02u8, 0x00u8, 0x00u8, 0x00u8,
    ],
  );

  let dynamic_map = DynamicMap {
    first_key: 1,
    first_value: 2,
    second_key: 3,
    second_value: 4,
  };
  let dynamic_map_bytes = encode(&dynamic_map);
  assert_bytes(
    dynamic_map_bytes.as_slice(),
    [
      0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x25u8, 0x02u8,
      0x12u8, 0x01u8, 0x00u8, 0x00u8, 0x00u8,
      0x12u8, 0x02u8, 0x00u8, 0x00u8, 0x00u8,
      0x12u8, 0x03u8, 0x00u8, 0x00u8, 0x00u8,
      0x12u8, 0x04u8, 0x00u8, 0x00u8, 0x00u8,
    ],
  );

  let mismatched = MismatchedSeq {};
  let mismatch = expect_encode_error(&mismatched);
  assert(mismatch.kind() == ErrorKind::InvalidState);
  assert_message(&mismatch, "sequence element count does not match its declaration");
}

@test
func binary_maps_allow_non_string_keys_and_reject_duplicates() {
  let mut ordered = BTreeMap::<i32, String>::new();
  ordered.insert(2, text_value("two"));
  ordered.insert(1, text_value("one"));
  let ordered_bytes = encode(&ordered);
  let ordered_back: BTreeMap<i32, String> = decode(ordered_bytes.as_slice());
  assert_eq!(ordered_back.len(), 2usize);
  let key_two = 2i32;
  match ordered_back.get(&key_two) {
    Option::Some(value) => assert_eq!(value.as_str(), "two"),
    Option::None => panic("missing integer-keyed entry"),
  }

  let mut hashed = HashMap::<bool, i32>::new();
  hashed.insert(true, 10);
  hashed.insert(false, 0);
  let hashed_bytes = encode(&hashed);
  let hashed_back: HashMap<bool, i32> = decode(hashed_bytes.as_slice());
  assert_eq!(hashed_back.len(), 2usize);
  let true_key = true;
  match hashed_back.get(&true_key) {
    Option::Some(value) => assert(*value == 10),
    Option::None => panic("missing bool-keyed entry"),
  }

  let mut chars = BTreeMap::<char, i32>::new();
  chars.insert('\n', 10);
  chars.insert('é', 20);
  let chars_bytes = encode(&chars);
  let chars_back: BTreeMap<char, i32> = decode(chars_bytes.as_slice());
  let newline = '\n';
  match chars_back.get(&newline) {
    Option::Some(value) => assert(*value == 10),
    Option::None => panic("missing char key"),
  }

  let mut duplicate_bytes = start_value();
  duplicate_bytes.push(0x25u8);
  duplicate_bytes.push(0x02u8);
  push_i32(&mut duplicate_bytes, 1);
  push_i32(&mut duplicate_bytes, 10);
  push_i32(&mut duplicate_bytes, 1);
  push_i32(&mut duplicate_bytes, 20);
  let duplicate = expect_decode_error::<BTreeMap<i32, i32>>(duplicate_bytes.as_slice());
  assert(duplicate.kind() == ErrorKind::DuplicateKey);
  assert_path(&duplicate, "[1].key");
  assert_message(&duplicate, "duplicate map key");

  let mut bad_value_bytes = start_value();
  bad_value_bytes.push(0x25u8);
  bad_value_bytes.push(0x01u8);
  push_i32(&mut bad_value_bytes, 1);
  bad_value_bytes.push(0x01u8);
  bad_value_bytes.push(0x02u8);
  let bad_value = expect_decode_error::<BTreeMap<i32, bool>>(bad_value_bytes.as_slice());
  assert(bad_value.kind() == ErrorKind::InvalidBool);
  assert_path(&bad_value, "[0].value");

  let mut bad_key_bytes = start_value();
  bad_key_bytes.push(0x25u8);
  bad_key_bytes.push(0x01u8);
  bad_key_bytes.push(0x12u8);
  bad_key_bytes.push(0x01u8);
  bad_key_bytes.push(0x00u8);
  bad_key_bytes.push(0x00u8);
  bad_key_bytes.push(0x00u8);
  push_i32(&mut bad_key_bytes, 5);
  let bad_key = expect_decode_error::<BTreeMap<String, i32>>(bad_key_bytes.as_slice());
  assert(bad_key.kind() == ErrorKind::TypeMismatch);
  assert_path(&bad_key, "[0].key");
}

@test
func binary_sets_roundtrip_and_reject_duplicates() {
  let mut ordered = BTreeSet::<i32>::new();
  ordered.insert(3);
  ordered.insert(1);
  ordered.insert(2);
  let ordered_bytes = encode(&ordered);
  let ordered_back: BTreeSet<i32> = decode(ordered_bytes.as_slice());
  assert_eq!(ordered_back.len(), 3usize);
  let two = 2i32;
  assert(ordered_back.contains(&two));

  let mut hashed = HashSet::<i32>::new();
  hashed.insert(5);
  let hashed_bytes = encode(&hashed);
  let hashed_back: HashSet<i32> = decode(hashed_bytes.as_slice());
  let five = 5i32;
  assert(hashed_back.contains(&five));

  let mut duplicate_bytes = start_value();
  duplicate_bytes.push(0x24u8);
  duplicate_bytes.push(0x03u8);
  push_i32(&mut duplicate_bytes, 1);
  push_i32(&mut duplicate_bytes, 2);
  push_i32(&mut duplicate_bytes, 1);
  let duplicate = expect_decode_error::<BTreeSet<i32>>(duplicate_bytes.as_slice());
  assert(duplicate.kind() == ErrorKind::DuplicateKey);
  assert_path(&duplicate, "[2]");
  assert_message(&duplicate, "duplicate set element");

  let mut duplicate_hash_bytes = start_value();
  duplicate_hash_bytes.push(0x24u8);
  duplicate_hash_bytes.push(0x02u8);
  push_i32(&mut duplicate_hash_bytes, 4);
  push_i32(&mut duplicate_hash_bytes, 4);
  let duplicate_hash =
    expect_decode_error::<HashSet<i32>>(duplicate_hash_bytes.as_slice());
  assert(duplicate_hash.kind() == ErrorKind::DuplicateKey);
  assert_path(&duplicate_hash, "[1]");
}

@test
func binary_structs_roundtrip_skip_unknown_fields_and_keep_order_free() {
  let point = Point { x: 3, y: 4 };
  let point_bytes = encode(&point);
  let point_back: Point = decode(point_bytes.as_slice());
  assert(point_back.x == 3);
  assert(point_back.y == 4);

  let mut reversed_bytes = start_value();
  reversed_bytes.push(0x26u8);
  reversed_bytes.push(0x02u8);
  push_field_i32(&mut reversed_bytes, "y", 4);
  push_field_i32(&mut reversed_bytes, "x", 3);
  let reversed: Point = decode(reversed_bytes.as_slice());
  assert(reversed.x == 3);
  assert(reversed.y == 4);

  let mut skipped_bytes = start_value();
  skipped_bytes.push(0x26u8);
  skipped_bytes.push(0x04u8);
  push_field_i32(&mut skipped_bytes, "y", 4);
  push_name(&mut skipped_bytes, "extra");
  skipped_bytes.push(0x24u8);
  skipped_bytes.push(0x03u8);
  push_i32(&mut skipped_bytes, 1);
  push_bool(&mut skipped_bytes, true);
  push_variant_header(&mut skipped_bytes, "Unit");
  skipped_bytes.push(0x00u8);
  push_name(&mut skipped_bytes, "also");
  skipped_bytes.push(0x03u8);
  push_text_payload(&mut skipped_bytes, "nine");
  push_field_i32(&mut skipped_bytes, "x", 3);
  let skipped: Point = decode(skipped_bytes.as_slice());
  assert(skipped.x == 3);
  assert(skipped.y == 4);

  let empty_value = Empty {};
  let empty_bytes = encode(&empty_value);
  let empty_back: Empty = decode(empty_bytes.as_slice());
  let _ = empty_back;

  let marker_value = Marker {};
  let marker_bytes = encode(&marker_value);
  let marker_back: Marker = decode(marker_bytes.as_slice());
  let _ = marker_back;

  let mut missing_bytes = start_value();
  missing_bytes.push(0x26u8);
  missing_bytes.push(0x01u8);
  push_field_i32(&mut missing_bytes, "x", 1);
  let missing = expect_decode_error::<Point>(missing_bytes.as_slice());
  assert(missing.kind() == ErrorKind::MissingField);
  assert_path(&missing, ".y");
  assert_message(&missing, "missing field \"y\" in struct \"Point\"");

  let mut duplicate_bytes = start_value();
  duplicate_bytes.push(0x26u8);
  duplicate_bytes.push(0x03u8);
  push_field_i32(&mut duplicate_bytes, "x", 1);
  push_field_i32(&mut duplicate_bytes, "x", 2);
  push_field_i32(&mut duplicate_bytes, "y", 3);
  let duplicate = expect_decode_error::<Point>(duplicate_bytes.as_slice());
  assert(duplicate.kind() == ErrorKind::DuplicateField);
  assert_path(&duplicate, ".x");
  assert_message(&duplicate, "duplicate field \"x\" in struct \"Point\"");

  let mut wrong_type_bytes = start_value();
  wrong_type_bytes.push(0x26u8);
  wrong_type_bytes.push(0x02u8);
  push_field_i32(&mut wrong_type_bytes, "x", 1);
  push_field_text(&mut wrong_type_bytes, "y", "bad");
  let wrong_type = expect_decode_error::<Point>(wrong_type_bytes.as_slice());
  assert(wrong_type.kind() == ErrorKind::TypeMismatch);
  assert_path(&wrong_type, ".y");

  let mut unknown_bytes = start_value();
  unknown_bytes.push(0x26u8);
  unknown_bytes.push(0x01u8);
  push_field_i32(&mut unknown_bytes, "extra", 1);
  let unknown = expect_decode_error::<Strict>(unknown_bytes.as_slice());
  assert(unknown.kind() == ErrorKind::UnknownField);
  assert_path(&unknown, ".extra");
  assert_message(&unknown, "unknown field \"extra\" in struct \"Strict\"");

  let mut wrong_shape = start_value();
  wrong_shape.push(0x24u8);
  wrong_shape.push(0x00u8);
  let wrong_struct_shape = expect_decode_error::<Point>(wrong_shape.as_slice());
  assert(wrong_struct_shape.kind() == ErrorKind::TypeMismatch);
  assert_message(&wrong_struct_shape, "expected struct");
}

@test
func binary_enum_variants_cover_all_shapes_and_paths() {
  let unit_value = Shape::Unit;
  let unit_bytes = encode(&unit_value);
  match decode::<Shape>(unit_bytes.as_slice()) {
    Shape::Unit => {}
    _ => panic("expected the unit variant"),
  }

  let newtype_value = Shape::Newtype(7);
  let newtype_bytes = encode(&newtype_value);
  match decode::<Shape>(newtype_bytes.as_slice()) {
    Shape::Newtype(value) => assert(value == 7),
    _ => panic("expected the newtype variant"),
  }

  let tuple_value = Shape::Tuple(1, 2);
  let tuple_bytes = encode(&tuple_value);
  match decode::<Shape>(tuple_bytes.as_slice()) {
    Shape::Tuple(first, second) => {
      assert(first == 1);
      assert(second == 2);
    }
    _ => panic("expected the tuple variant"),
  }

  let named_value = Shape::Named { a: 3, b: true };
  let named_bytes = encode(&named_value);
  match decode::<Shape>(named_bytes.as_slice()) {
    Shape::Named { a, b } => {
      assert(a == 3);
      assert(b);
    }
    _ => panic("expected the named variant"),
  }

  let mut unknown_bytes = start_value();
  push_variant_header(&mut unknown_bytes, "Other");
  unknown_bytes.push(0x00u8);
  let unknown = expect_decode_error::<Shape>(unknown_bytes.as_slice());
  assert(unknown.kind() == ErrorKind::UnknownVariant);
  assert_path(&unknown, "::Other");
  assert_message(&unknown, "unknown variant \"Other\" for enum \"Shape\"");

  let mut bad_unit_bytes = start_value();
  push_variant_header(&mut bad_unit_bytes, "Unit");
  push_bool(&mut bad_unit_bytes, true);
  let bad_unit = expect_decode_error::<Shape>(bad_unit_bytes.as_slice());
  assert(bad_unit.kind() == ErrorKind::TypeMismatch);
  assert_path(&bad_unit, "::Unit");
  assert_message(&bad_unit, "expected unit payload for unit variant");

  let mut bad_newtype_bytes = start_value();
  push_variant_header(&mut bad_newtype_bytes, "Newtype");
  push_text_payload(&mut bad_newtype_bytes, "bad");
  let bad_newtype = expect_decode_error::<Shape>(bad_newtype_bytes.as_slice());
  assert(bad_newtype.kind() == ErrorKind::TypeMismatch);
  assert_path(&bad_newtype, "::Newtype");

  let mut bad_tuple_bytes = start_value();
  push_variant_header(&mut bad_tuple_bytes, "Tuple");
  bad_tuple_bytes.push(0x24u8);
  bad_tuple_bytes.push(0x02u8);
  push_i32(&mut bad_tuple_bytes, 1);
  push_bool(&mut bad_tuple_bytes, true);
  let bad_tuple = expect_decode_error::<Shape>(bad_tuple_bytes.as_slice());
  assert(bad_tuple.kind() == ErrorKind::TypeMismatch);
  assert_path(&bad_tuple, "::Tuple[1]");

  let mut bad_named_bytes = start_value();
  push_variant_header(&mut bad_named_bytes, "Named");
  bad_named_bytes.push(0x26u8);
  bad_named_bytes.push(0x02u8);
  push_field_text(&mut bad_named_bytes, "a", "bad");
  push_field_bool(&mut bad_named_bytes, "b", true);
  let bad_named = expect_decode_error::<Shape>(bad_named_bytes.as_slice());
  assert(bad_named.kind() == ErrorKind::TypeMismatch);
  assert_path(&bad_named, "::Named.a");

  let mut nested_bytes = start_value();
  nested_bytes.push(0x24u8);
  nested_bytes.push(0x02u8);
  let first_point = Point { x: 1, y: 2 };
  let first_encoded = encode(&first_point);
  push_encoded_payload(&mut nested_bytes, first_encoded.as_slice());
  nested_bytes.push(0x26u8);
  nested_bytes.push(0x02u8);
  push_field_i32(&mut nested_bytes, "x", 3);
  push_field_text(&mut nested_bytes, "y", "bad");
  let nested_error = expect_decode_error::<Vec<Point>>(nested_bytes.as_slice());
  assert(nested_error.kind() == ErrorKind::TypeMismatch);
  assert_path(&nested_error, "[1].y");
}

@test
func binary_derived_helpers_order_aliases_defaults_and_skip_agree() {
  let record = BinaryRecord {
    firstValue: 1,
    secondValue: text_value("two"),
    secret: 9,
    localOnly: 7,
    writeOnly: true,
  };
  let record_bytes = encode(&record);
  let record_back: BinaryRecord = decode(record_bytes.as_slice());
  assert(record_back.firstValue == 1);
  assert_eq!(record_back.secondValue.as_str(), "two");
  assert(record_back.secret == 0);
  assert(record_back.localOnly == 0);
  assert(!record_back.writeOnly);

  let mut crafted_bytes = start_value();
  crafted_bytes.push(0x26u8);
  crafted_bytes.push(0x06u8);
  push_field_bool(&mut crafted_bytes, "write_only", true);
  push_field_i32(&mut crafted_bytes, "unknown", 42);
  push_name(&mut crafted_bytes, "legacy");
  push_text_payload(&mut crafted_bytes, "aliased");
  push_name(&mut crafted_bytes, "secret");
  push_i32(&mut crafted_bytes, 5);
  push_field_i32(&mut crafted_bytes, "first_value", 3);
  push_name(&mut crafted_bytes, "transient_unknown");
  crafted_bytes.push(0x03u8);
  push_text_payload(&mut crafted_bytes, "ignored");
  let crafted: BinaryRecord = decode(crafted_bytes.as_slice());
  assert(crafted.firstValue == 3);
  assert_eq!(crafted.secondValue.as_str(), "aliased");
  assert(crafted.secret == 0);
  assert(crafted.localOnly == 0);
  assert(!crafted.writeOnly);

  let mut duplicate_bytes = start_value();
  duplicate_bytes.push(0x26u8);
  duplicate_bytes.push(0x03u8);
  push_field_i32(&mut duplicate_bytes, "first_value", 1);
  push_field_i32(&mut duplicate_bytes, "first_value", 2);
  push_field_text(&mut duplicate_bytes, "explicit", "x");
  let duplicate = expect_decode_error::<BinaryRecord>(duplicate_bytes.as_slice());
  assert(duplicate.kind() == ErrorKind::DuplicateField);
  assert_path(&duplicate, ".first_value");

  let mut unknown_strict_bytes = start_value();
  unknown_strict_bytes.push(0x26u8);
  unknown_strict_bytes.push(0x02u8);
  push_field_i32(&mut unknown_strict_bytes, "required", 1);
  push_field_i32(&mut unknown_strict_bytes, "extra", 2);
  let unknown = expect_decode_error::<BinaryStrict>(unknown_strict_bytes.as_slice());
  assert(unknown.kind() == ErrorKind::UnknownField);
  assert_path(&unknown, ".extra");

  let mut defaulted_bytes = start_value();
  defaulted_bytes.push(0x26u8);
  defaulted_bytes.push(0x01u8);
  push_field_i32(&mut defaulted_bytes, "required", 5);
  let defaulted: BinaryStrict = decode(defaulted_bytes.as_slice());
  assert(defaulted.required == 5);
  assert(defaulted.optional == 0);

  let automatic = BinaryEvent::Unit;
  let automatic_bytes = encode(&automatic);
  match decode::<BinaryEvent>(automatic_bytes.as_slice()) {
    BinaryEvent::Unit => {}
    _ => panic("expected the unit variant"),
  }

  let custom = BinaryEvent::Newtype(text_value("payload"));
  let custom_bytes = encode(&custom);
  match decode::<BinaryEvent>(custom_bytes.as_slice()) {
    BinaryEvent::Newtype(text) => assert_eq!(text.as_str(), "payload"),
    _ => panic("expected the newtype variant"),
  }

  let mut alias_custom_bytes = start_value();
  push_variant_header(&mut alias_custom_bytes, "old");
  push_text_payload(&mut alias_custom_bytes, "aliased");
  match decode::<BinaryEvent>(alias_custom_bytes.as_slice()) {
    BinaryEvent::Newtype(text) => assert_eq!(text.as_str(), "aliased"),
    _ => panic("expected the aliased newtype variant"),
  }

  let tuple = BinaryEvent::Tuple(4, true);
  let tuple_bytes = encode(&tuple);
  match decode::<BinaryEvent>(tuple_bytes.as_slice()) {
    BinaryEvent::Tuple(first, second) => {
      assert(first == 4);
      assert(second);
    }
    _ => panic("expected the tuple variant"),
  }

  let mut alias_tuple_bytes = start_value();
  push_variant_header(&mut alias_tuple_bytes, "pair");
  alias_tuple_bytes.push(0x24u8);
  alias_tuple_bytes.push(0x02u8);
  push_i32(&mut alias_tuple_bytes, 9);
  push_bool(&mut alias_tuple_bytes, false);
  match decode::<BinaryEvent>(alias_tuple_bytes.as_slice()) {
    BinaryEvent::Tuple(first, second) => {
      assert(first == 9);
      assert(!second);
    }
    _ => panic("expected the aliased tuple variant"),
  }

  let mut named_bytes = start_value();
  push_variant_header(&mut named_bytes, "named");
  named_bytes.push(0x26u8);
  named_bytes.push(0x02u8);
  push_field_text(&mut named_bytes, "name", "field alias");
  push_field_i32(&mut named_bytes, "full_name", 11);
  match decode::<BinaryEvent>(named_bytes.as_slice()) {
    BinaryEvent::Named { fullName, title, note } => {
      assert(fullName == 11);
      assert_eq!(title.as_str(), "field alias");
      assert_eq!(note.as_str(), "");
    }
    _ => panic("expected the named variant"),
  }
}

@test
func binary_skip_value_validates_payloads_and_limits() {
  let mut invalid_bool_bytes = start_value();
  invalid_bool_bytes.push(0x26u8);
  invalid_bool_bytes.push(0x03u8);
  push_field_i32(&mut invalid_bool_bytes, "x", 1);
  push_name(&mut invalid_bool_bytes, "extra");
  invalid_bool_bytes.push(0x01u8);
  invalid_bool_bytes.push(0x02u8);
  push_field_i32(&mut invalid_bool_bytes, "y", 2);
  let invalid_bool =
    expect_decode_error::<Point>(invalid_bool_bytes.as_slice());
  assert(invalid_bool.kind() == ErrorKind::InvalidBool);
  assert_path(&invalid_bool, ".extra");

  let mut invalid_utf8_bytes = start_value();
  invalid_utf8_bytes.push(0x26u8);
  invalid_utf8_bytes.push(0x03u8);
  push_field_i32(&mut invalid_utf8_bytes, "x", 1);
  push_name(&mut invalid_utf8_bytes, "extra");
  invalid_utf8_bytes.push(0x23u8);
  invalid_utf8_bytes.push(0x02u8);
  invalid_utf8_bytes.push(0xFFu8);
  invalid_utf8_bytes.push(0xFEu8);
  push_field_i32(&mut invalid_utf8_bytes, "y", 2);
  let invalid_utf8 =
    expect_decode_error::<Point>(invalid_utf8_bytes.as_slice());
  assert(invalid_utf8.kind() == ErrorKind::InvalidUtf8);
  assert_path(&invalid_utf8, ".extra");

  let mut invalid_char_bytes = start_value();
  invalid_char_bytes.push(0x26u8);
  invalid_char_bytes.push(0x03u8);
  push_field_i32(&mut invalid_char_bytes, "x", 1);
  push_name(&mut invalid_char_bytes, "extra");
  invalid_char_bytes.push(0x22u8);
  invalid_char_bytes.push(0x00u8);
  invalid_char_bytes.push(0xD8u8);
  invalid_char_bytes.push(0x00u8);
  invalid_char_bytes.push(0x00u8);
  push_field_i32(&mut invalid_char_bytes, "y", 2);
  let invalid_char =
    expect_decode_error::<Point>(invalid_char_bytes.as_slice());
  assert(invalid_char.kind() == ErrorKind::InvalidChar);
  assert_path(&invalid_char, ".extra");

  let mut collection_limit_bytes = start_value();
  collection_limit_bytes.push(0x26u8);
  collection_limit_bytes.push(0x03u8);
  push_field_i32(&mut collection_limit_bytes, "x", 1);
  push_name(&mut collection_limit_bytes, "extra");
  collection_limit_bytes.push(0x24u8);
  collection_limit_bytes.push(0x04u8);
  push_i32(&mut collection_limit_bytes, 1);
  push_i32(&mut collection_limit_bytes, 2);
  push_i32(&mut collection_limit_bytes, 3);
  push_i32(&mut collection_limit_bytes, 4);
  push_field_i32(&mut collection_limit_bytes, "y", 2);
  let collection_limit = custom_limits(8usize, 3usize, 64usize);
  let skip_collection = expect_decode_error_with::<Point>(
    collection_limit_bytes.as_slice(),
    collection_limit,
  );
  assert(skip_collection.kind() == ErrorKind::LengthLimit);
  assert_path(&skip_collection, ".extra");

  let mut depth_limit_bytes = start_value();
  depth_limit_bytes.push(0x26u8);
  depth_limit_bytes.push(0x03u8);
  push_field_i32(&mut depth_limit_bytes, "x", 1);
  push_name(&mut depth_limit_bytes, "extra");
  depth_limit_bytes.push(0x24u8);
  depth_limit_bytes.push(0x01u8);
  depth_limit_bytes.push(0x24u8);
  depth_limit_bytes.push(0x01u8);
  push_i32(&mut depth_limit_bytes, 1);
  push_field_i32(&mut depth_limit_bytes, "y", 2);
  let depth_limit = custom_limits(2usize, 8usize, 64usize);
  let skip_depth = expect_decode_error_with::<Point>(
    depth_limit_bytes.as_slice(),
    depth_limit,
  );
  assert(skip_depth.kind() == ErrorKind::DepthLimit);
  assert_path(&skip_depth, ".extra[0]");

  let mut string_limit_bytes = start_value();
  string_limit_bytes.push(0x26u8);
  string_limit_bytes.push(0x03u8);
  push_field_i32(&mut string_limit_bytes, "x", 1);
  push_name(&mut string_limit_bytes, "extra");
  push_text_payload(&mut string_limit_bytes, "longer");
  push_field_i32(&mut string_limit_bytes, "y", 2);
  let string_limit = custom_limits(8usize, 8usize, 5usize);
  let skip_string = expect_decode_error_with::<Point>(
    string_limit_bytes.as_slice(),
    string_limit,
  );
  assert(skip_string.kind() == ErrorKind::LengthLimit);
  assert_path(&skip_string, ".extra");

  let mut variant_limit_bytes = start_value();
  variant_limit_bytes.push(0x26u8);
  variant_limit_bytes.push(0x03u8);
  push_field_i32(&mut variant_limit_bytes, "x", 1);
  push_name(&mut variant_limit_bytes, "extra");
  push_variant_header(&mut variant_limit_bytes, "Unit");
  variant_limit_bytes.push(0x00u8);
  push_field_i32(&mut variant_limit_bytes, "y", 2);
  let variant_limit = expect_decode_error_with::<Point>(
    variant_limit_bytes.as_slice(),
    custom_limits(1usize, 8usize, 64usize),
  );
  assert(variant_limit.kind() == ErrorKind::DepthLimit);
  assert_path(&variant_limit, ".extra");
}

@test
func binary_container_errors_and_limits_cover_framing_boundaries() {
  let mut wrong_seq_bytes = start_value();
  wrong_seq_bytes.push(0x25u8);
  wrong_seq_bytes.push(0x00u8);
  let wrong_seq = expect_decode_error::<Vec<i32>>(wrong_seq_bytes.as_slice());
  assert(wrong_seq.kind() == ErrorKind::TypeMismatch);
  assert_message(&wrong_seq, "expected sequence");

  let mut count_limit_bytes = start_value();
  count_limit_bytes.push(0x24u8);
  count_limit_bytes.push(0x0Au8);
  count_limit_bytes.push(0x12u8);
  let count_limit =
    expect_decode_error::<Vec<i32>>(count_limit_bytes.as_slice());
  assert(count_limit.kind() == ErrorKind::LengthLimit);

  let mut truncated_bytes = start_value();
  truncated_bytes.push(0x24u8);
  truncated_bytes.push(0x02u8);
  push_i32(&mut truncated_bytes, 1);
  let truncated = expect_decode_error::<Vec<i32>>(truncated_bytes.as_slice());
  assert(truncated.kind() == ErrorKind::UnexpectedEnd);
  assert_path(&truncated, "[1]");

  let mut trailing_bytes = start_value();
  trailing_bytes.push(0x24u8);
  trailing_bytes.push(0x00u8);
  trailing_bytes.push(0x6Au8);
  let trailing = expect_decode_error::<Vec<i32>>(trailing_bytes.as_slice());
  assert(trailing.kind() == ErrorKind::TrailingData);

  let mut collection_limit_bytes = start_value();
  collection_limit_bytes.push(0x24u8);
  collection_limit_bytes.push(0x02u8);
  push_i32(&mut collection_limit_bytes, 1);
  push_i32(&mut collection_limit_bytes, 2);
  let collection_limit = custom_limits(8usize, 1usize, 64usize);
  let decode_collection = expect_decode_error_with::<Vec<i32>>(
    collection_limit_bytes.as_slice(),
    collection_limit,
  );
  assert(decode_collection.kind() == ErrorKind::LengthLimit);

  let mut vector = Vec::<i32>::new();
  vector.push(1);
  vector.push(2);
  let encode_collection = expect_encode_error_with(&vector, collection_limit);
  assert(encode_collection.kind() == ErrorKind::LengthLimit);

  let mut struct_limit_bytes = start_value();
  struct_limit_bytes.push(0x26u8);
  struct_limit_bytes.push(0x02u8);
  push_field_i32(&mut struct_limit_bytes, "x", 1);
  push_field_i32(&mut struct_limit_bytes, "y", 2);
  let struct_limit = expect_decode_error_with::<Point>(
    struct_limit_bytes.as_slice(),
    collection_limit,
  );
  assert(struct_limit.kind() == ErrorKind::LengthLimit);

  let point = Point { x: 1, y: 2 };
  let encode_struct = expect_encode_error_with(&point, collection_limit);
  assert(encode_struct.kind() == ErrorKind::LengthLimit);

  let mut name_limit_bytes = start_value();
  name_limit_bytes.push(0x26u8);
  name_limit_bytes.push(0x01u8);
  push_name(&mut name_limit_bytes, "x");
  push_i32(&mut name_limit_bytes, 1);
  let name_limit = custom_limits(8usize, 8usize, 0usize);
  let decode_name = expect_decode_error_with::<Point>(
    name_limit_bytes.as_slice(),
    name_limit,
  );
  assert(decode_name.kind() == ErrorKind::LengthLimit);
}
