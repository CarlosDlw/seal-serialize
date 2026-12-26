// Integration tests for JSON containers, framing, built-in container
// implementations, and manual struct and enum traits. They use only the public
// package API through the consumer alias.

use core::cmp::Ordering;
use seal_serialize::Decoder;
use seal_serialize::Deserialize;
use seal_serialize::Error;
use seal_serialize::ErrorKind;
use seal_serialize::Limits;
use seal_serialize::Serialize;
use seal_serialize::Serializer;
use seal_serialize::VariantShape;
use seal_serialize::json;
use std::btreemap::BTreeMap;
use std::btreeset::BTreeSet;
use std::boxed::Box;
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

struct Pair {
  first: i32,
  second: i32,
}

impl Serialize for Pair {
  func serialize<S: Serializer>(self: *Pair, serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_seq(Option::Some(2usize))?;
    serializer.serialize_i32((*self).first)?;
    serializer.serialize_i32((*self).second)?;
    serializer.serialize_seq_end()
  }
}

impl Deserialize for Pair {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<Pair, Error> {
    decoder.begin_seq()?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple struct has too few elements",
      ));
    }
    let first = <i32 as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple struct has too few elements",
      ));
    }
    let second = <i32 as Deserialize>::deserialize(decoder)?;
    if decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple struct has too many elements",
      ));
    }
    decoder.end_seq()?;
    Result::Ok(Pair {
      first: first,
      second: second,
    })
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

static mut ARRAY_DROPS: usize = 0usize;

struct DropProbe {
  value: i32,
}

impl Drop for DropProbe {
  func drop(self: *mut DropProbe) {
    let _ = self;
    unsafe {
      ARRAY_DROPS += 1usize;
    }
  }
}

impl Deserialize for DropProbe {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<DropProbe, Error> {
    let value = <i32 as Deserialize>::deserialize(decoder)?;
    Result::Ok(DropProbe { value: value })
  }
}

struct CompositeKey {
  value: i32,
}

impl PartialEq for CompositeKey {
  func eq(self: *CompositeKey, other: *CompositeKey) -> bool {
    (*self).value == (*other).value
  }
}

impl Eq for CompositeKey {}

impl PartialOrd for CompositeKey {
  func partial_cmp(self: *CompositeKey, other: *CompositeKey) -> Option<Ordering> {
    Option::Some((*self).cmp(other))
  }
}

impl Ord for CompositeKey {
  func cmp(self: *CompositeKey, other: *CompositeKey) -> Ordering {
    if (*self).value < (*other).value {
      Ordering::Less
    } else if (*self).value > (*other).value {
      Ordering::Greater
    } else {
      Ordering::Equal
    }
  }
}

impl Serialize for CompositeKey {
  func serialize<S: Serializer>(
    self: *CompositeKey,
    serializer: *mut S,
  ) -> Result<(), Error> {
    serializer.serialize_seq(Option::Some(1usize))?;
    serializer.serialize_i32((*self).value)?;
    serializer.serialize_seq_end()
  }
}

impl Deserialize for CompositeKey {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<CompositeKey, Error> {
    decoder.begin_seq()?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "key sequence is empty",
      ));
    }
    let value = <i32 as Deserialize>::deserialize(decoder)?;
    if decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "key sequence has extra elements",
      ));
    }
    decoder.end_seq()?;
    Result::Ok(CompositeKey { value: value })
  }
}

func error_text(error: *Error) -> String {
  format!("error: {}", error)
}

func encode<T: Serialize + ?Sized>(value: *T) -> String {
  match json::to_string(value) {
    Result::Ok(text) => text,
    Result::Err(error) => {
      let message = error_text(&error);
      panic(message.as_str())
    }
  }
}

func encode_with<T: Serialize + ?Sized>(value: *T, limits: Limits) -> String {
  match json::to_string_with(value, limits) {
    Result::Ok(text) => text,
    Result::Err(error) => {
      let message = error_text(&error);
      panic(message.as_str())
    }
  }
}

func decode<T: Deserialize>(text: *str) -> T {
  match json::from_str::<T>(text) {
    Result::Ok(value) => value,
    Result::Err(error) => {
      let message = error_text(&error);
      panic(message.as_str())
    }
  }
}

func decode_with<T: Deserialize>(text: *str, limits: Limits) -> T {
  match json::from_str_with::<T>(text, limits) {
    Result::Ok(value) => value,
    Result::Err(error) => {
      let message = error_text(&error);
      panic(message.as_str())
    }
  }
}

func expect_decode_error<T: Deserialize>(text: *str) -> Error {
  match json::from_str::<T>(text) {
    Result::Ok(_) => panic("expected a decode error"),
    Result::Err(error) => error,
  }
}

func expect_decode_error_with<T: Deserialize>(text: *str, limits: Limits) -> Error {
  match json::from_str_with::<T>(text, limits) {
    Result::Ok(_) => panic("expected a decode error"),
    Result::Err(error) => error,
  }
}

func expect_encode_error<T: Serialize + ?Sized>(value: *T) -> Error {
  match json::to_string(value) {
    Result::Ok(_) => panic("expected an encode error"),
    Result::Err(error) => error,
  }
}

func expect_encode_error_with<T: Serialize + ?Sized>(value: *T, limits: Limits) -> Error {
  match json::to_string_with(value, limits) {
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
func json_sequences_tuples_arrays_and_vectors_roundtrip() {
  assert_eq!(encode_copy_i32_tuple().as_str(), "[9]");
  let single: (i32,) = decode("[9]");
  assert(single.0 == 9);

  let triple = (1i32, 2i32, 3i32);
  assert_eq!(encode(&triple).as_str(), "[1,2,3]");
  let triple_back: (i32, i32, i32) = decode("[1,2,3]");
  assert(triple_back.0 == 1);
  assert(triple_back.1 == 2);
  assert(triple_back.2 == 3);

  let wide = (
    1i32, 2i32, 3i32, 4i32, 5i32, 6i32, 7i32, 8i32,
    9i32, 10i32, 11i32, 12i32, 13i32, 14i32, 15i32, 16i32,
  );
  assert_eq!(
    encode(&wide).as_str(),
    "[1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16]",
  );
  let wide_back: (i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32) =
    decode("[1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16]");
  assert(wide_back.0 == 1);
  assert(wide_back.15 == 16);

  let array = [1i32, 2i32, 3i32];
  assert_eq!(encode(&array).as_str(), "[1,2,3]");
  let array_back: [i32; 3] = decode("[1,2,3]");
  assert(array_back[0] == 1);
  assert(array_back[2] == 3);

  let mut vector = Vec::<i32>::new();
  assert_eq!(encode(&vector).as_str(), "[]");
  let mut index = 0i32;
  while index < 3 {
    vector.push(index);
    index += 1;
  }
  assert_eq!(encode(&vector).as_str(), "[0,1,2]");
  assert_eq!(encode(vector.as_slice()).as_str(), "[0,1,2]");
  let vector_back: Vec<i32> = decode("[0,1,2]");
  assert_eq!(vector_back.len(), 3usize);
  assert(vector_back[0] == 0);
  assert(vector_back[2] == 2);

  let nested: Vec<Vec<Option<i32>>> = decode("[[1,null],[]]");
  assert_eq!(nested.len(), 2usize);
  assert_eq!(nested[0].len(), 2usize);
  match nested[0][1] {
    Option::None => {}
    Option::Some(_) => panic("expected None"),
  }
  assert(nested[1].is_empty());
}

func encode_copy_i32_tuple() -> String {
  let value = (9i32,);
  encode(&value)
}

@test
func json_sequence_lengths_and_errors_are_checked() {
  let tuple_few = expect_decode_error::<(i32, i32)>("[1]");
  assert(tuple_few.kind() == ErrorKind::Syntax);
  assert_message(&tuple_few, "tuple has too few elements");

  let tuple_many = expect_decode_error::<(i32, i32)>("[1,2,3]");
  assert(tuple_many.kind() == ErrorKind::Syntax);
  assert_message(&tuple_many, "tuple has too many elements");
  assert_path(&tuple_many, "[2]");

  let array_few = expect_decode_error::<[i32; 2]>("[1]");
  assert(array_few.kind() == ErrorKind::Syntax);
  assert_message(&array_few, "array has too few elements");

  let array_many = expect_decode_error::<[i32; 2]>("[1,2,3]");
  assert(array_many.kind() == ErrorKind::Syntax);
  assert_message(&array_many, "array has too many elements");

  let trailing_comma = expect_decode_error::<Vec<i32>>("[1,]");
  assert(trailing_comma.kind() == ErrorKind::Syntax);
  assert(trailing_comma.offset() == 3usize);

  let missing_comma = expect_decode_error::<Vec<i32>>("[1 2]");
  assert(missing_comma.kind() == ErrorKind::Syntax);

  let trailing_data = expect_decode_error::<Vec<i32>>("[1] x");
  assert(trailing_data.kind() == ErrorKind::TrailingData);

  let wrong_shape = expect_decode_error::<Vec<i32>>("{}");
  assert(wrong_shape.kind() == ErrorKind::TypeMismatch);
}

@test
func json_array_decode_cleanup_drops_initialized_elements() {
  unsafe {
    ARRAY_DROPS = 0usize;
  }
  let failed = expect_decode_error::<[DropProbe; 3]>("[1,2,\"bad\"]");
  assert(failed.kind() == ErrorKind::TypeMismatch);
  assert_path(&failed, "[2]");
  unsafe {
    assert(ARRAY_DROPS == 2usize);
  }

  let decoded: [DropProbe; 2] = decode("[1,2]");
  assert(decoded[0].value == 1);
  unsafe {
    assert(ARRAY_DROPS == 2usize);
  }
  drop(decoded);
  unsafe {
    assert(ARRAY_DROPS == 4usize);
  }
}

@test
func json_result_box_reference_and_pointer_roundtrip() {
  let ok_value: Result<i32, String> = Result::Ok(7);
  assert_eq!(encode(&ok_value).as_str(), "{\"Ok\":7}");
  let ok_back: Result<i32, String> = decode("{\"Ok\":7}");
  match ok_back {
    Result::Ok(value) => assert(value == 7),
    Result::Err(_) => panic("expected Ok"),
  }

  let err_value: Result<i32, String> = Result::Err(text_value("bad"));
  assert_eq!(encode(&err_value).as_str(), "{\"Err\":\"bad\"}");
  let err_back: Result<i32, String> = decode("{\"Err\":\"bad\"}");
  match err_back {
    Result::Ok(_) => panic("expected Err"),
    Result::Err(error) => assert_eq!(error.as_str(), "bad"),
  }

  let unknown_result = expect_decode_error::<Result<i32, String>>("{\"Other\":1}");
  assert(unknown_result.kind() == ErrorKind::UnknownVariant);
  assert_message(&unknown_result, "unknown variant \"Other\" for enum \"Result\"");

  let boxed = boxed_i32(5);
  assert_eq!(encode(&boxed).as_str(), "5");
  let boxed_back: Box<i32> = decode("5");
  assert(*boxed_back == 5);

  let number = 42i32;
  let reference: *i32 = &number;
  match json::to_string::<*i32>(&reference) {
    Result::Ok(text) => assert_eq!(text.as_str(), "42"),
    Result::Err(error) => {
      let message = error_text(&error);
      panic(message.as_str())
    }
  }
}

@test
func json_maps_roundtrip_with_sorted_and_hashed_tables() {
  let mut ordered = BTreeMap::<i32, i32>::new();
  ordered.insert(3, 30);
  ordered.insert(1, 10);
  ordered.insert(2, 20);
  assert_eq!(encode(&ordered).as_str(), "{\"1\":10,\"2\":20,\"3\":30}");
  let back: BTreeMap<i32, i32> = decode("{\"3\":30,\"1\":10,\"2\":20}");
  let key = 2i32;
  match back.get(&key) {
    Option::Some(value) => assert(*value == 20),
    Option::None => panic("missing map entry"),
  }
  assert_eq!(back.len(), 3usize);

  let mut hashed = HashMap::<i32, i32>::new();
  hashed.insert(7, 70);
  assert_eq!(encode(&hashed).as_str(), "{\"7\":70}");
  let hashed_back: HashMap<i32, i32> = decode("{\"7\":70}");
  let hashed_key = 7i32;
  match hashed_back.get(&hashed_key) {
    Option::Some(value) => assert(*value == 70),
    Option::None => panic("missing hash map entry"),
  }

  let empty_map = BTreeMap::<i32, i32>::new();
  assert_eq!(encode(&empty_map).as_str(), "{}");
  let empty_back: BTreeMap<i32, i32> = decode("{}");
  assert(empty_back.is_empty());

  let mut strings = BTreeMap::<String, i32>::new();
  let a_key = text_value("a");
  let b_key = text_value("b");
  strings.insert(b_key, 2);
  strings.insert(a_key, 1);
  assert_eq!(encode(&strings).as_str(), "{\"a\":1,\"b\":2}");
  let strings_back: BTreeMap<String, i32> = decode("{\"a\":1,\"b\":2}");
  let lookup = text_value("b");
  match strings_back.get(&lookup) {
    Option::Some(value) => assert(*value == 2),
    Option::None => panic("missing string-keyed entry"),
  }
}

@test
func json_map_keys_cover_supported_scalars_and_escapes() {
  let mut bools = BTreeMap::<bool, i32>::new();
  bools.insert(true, 1);
  bools.insert(false, 0);
  assert_eq!(encode(&bools).as_str(), "{\"false\":0,\"true\":1}");
  let bools_back: BTreeMap<bool, i32> = decode("{\"true\":1,\"false\":0}");
  let true_key = true;
  match bools_back.get(&true_key) {
    Option::Some(value) => assert(*value == 1),
    Option::None => panic("missing boolean key"),
  }

  let mut chars = BTreeMap::<char, i32>::new();
  chars.insert('\n', 10);
  assert_eq!(encode(&chars).as_str(), "{\"\\n\":10}");
  let chars_back: BTreeMap<char, i32> = decode("{\"\\n\":10}");
  let newline = '\n';
  match chars_back.get(&newline) {
    Option::Some(value) => assert(*value == 10),
    Option::None => panic("missing character key"),
  }

  let empty_key = text_value("");
  let mut empty_map = BTreeMap::<String, i32>::new();
  assert_eq!(encode(&empty_map).as_str(), "{}");
  empty_map.insert(empty_key, 5);
  assert_eq!(encode(&empty_map).as_str(), "{\"\":5}");
  let empty_back: BTreeMap<String, i32> = decode("{\"\":5}");
  let empty_lookup = text_value("");
  match empty_back.get(&empty_lookup) {
    Option::Some(value) => assert(*value == 5),
    Option::None => panic("missing empty key"),
  }

  let escaped: BTreeMap<String, i32> = decode("{\"a\\nb\":1,\"\\u00e9\":2}");
  let control_key = text_value("a\nb");
  let unicode_key = text_value("é");
  match escaped.get(&control_key) {
    Option::Some(value) => assert(*value == 1),
    Option::None => panic("missing escaped key"),
  }
  match escaped.get(&unicode_key) {
    Option::Some(value) => assert(*value == 2),
    Option::None => panic("missing unicode key"),
  }
}

@test
func json_map_keys_reject_bad_syntax_and_unsupported_shapes() {
  let bad_bool = expect_decode_error::<BTreeMap<bool, i32>>("{\"yes\":1}");
  assert(bad_bool.kind() == ErrorKind::InvalidBool);
  assert_path(&bad_bool, "[0].key");

  let leading_zero = expect_decode_error::<BTreeMap<i32, i32>>("{\"01\":1}");
  assert(leading_zero.kind() == ErrorKind::InvalidNumber);
  assert_path(&leading_zero, "[0].key");

  let negative_unsigned = expect_decode_error::<BTreeMap<u8, i32>>("{\"-0\":1}");
  assert(negative_unsigned.kind() == ErrorKind::NumberOutOfRange);
  assert_path(&negative_unsigned, "[0].key");

  let range_error = expect_decode_error::<BTreeMap<u8, i32>>("{\"256\":1}");
  assert(range_error.kind() == ErrorKind::NumberOutOfRange);
  assert_path(&range_error, "[0].key");

  let mut composite_map = BTreeMap::<CompositeKey, i32>::new();
  composite_map.insert(CompositeKey { value: 1 }, 9);
  let encode_error = expect_encode_error(&composite_map);
  assert(encode_error.kind() == ErrorKind::UnsupportedMapKey);
  assert_path(&encode_error, "[0].key");

  let decode_error = expect_decode_error::<BTreeMap<CompositeKey, i32>>("{\"x\":1}");
  assert(decode_error.kind() == ErrorKind::UnsupportedMapKey);
  assert_path(&decode_error, "[0].key");
}

@test
func json_maps_reject_duplicate_keys_and_report_value_paths() {
  let duplicate = expect_decode_error::<BTreeMap<String, i32>>("{\"a\":1,\"a\":2}");
  assert(duplicate.kind() == ErrorKind::DuplicateKey);
  assert_path(&duplicate, "[1].key");
  assert_message(&duplicate, "duplicate map key");

  let bad_value = expect_decode_error::<BTreeMap<i32, i32>>("{\"1\":\"x\"}");
  assert(bad_value.kind() == ErrorKind::TypeMismatch);
  assert_path(&bad_value, "[0].value");

  let map_key_error = expect_decode_error::<BTreeMap<i32, i32>>("{\"x\":1}");
  assert(map_key_error.kind() == ErrorKind::InvalidNumber);
  assert_path(&map_key_error, "[0].key");
}

@test
func json_sets_roundtrip_and_reject_duplicates() {
  let mut ordered = BTreeSet::<i32>::new();
  ordered.insert(3);
  ordered.insert(1);
  ordered.insert(2);
  assert_eq!(encode(&ordered).as_str(), "[1,2,3]");
  let ordered_back: BTreeSet<i32> = decode("[3,1,2]");
  assert_eq!(ordered_back.len(), 3usize);
  let two = 2i32;
  assert(ordered_back.contains(&two));

  let mut hashed = HashSet::<i32>::new();
  hashed.insert(5);
  assert_eq!(encode(&hashed).as_str(), "[5]");
  let hashed_back: HashSet<i32> = decode("[5]");
  let five = 5i32;
  assert(hashed_back.contains(&five));

  let empty_set = BTreeSet::<i32>::new();
  assert_eq!(encode(&empty_set).as_str(), "[]");

  let duplicate = expect_decode_error::<BTreeSet<i32>>("[1,2,1]");
  assert(duplicate.kind() == ErrorKind::DuplicateKey);
  assert_path(&duplicate, "[2]");
  assert_message(&duplicate, "duplicate set element");

  let duplicate_hash = expect_decode_error::<HashSet<i32>>("[4,4]");
  assert(duplicate_hash.kind() == ErrorKind::DuplicateKey);
  assert_path(&duplicate_hash, "[1]");
}

@test
func json_named_structs_roundtrip_and_skip_unknown_fields() {
  let point = Point { x: 3, y: 4 };
  assert_eq!(encode(&point).as_str(), "{\"x\":3,\"y\":4}");
  let back: Point = decode("{\"y\":4,\"x\":3}");
  assert(back.x == 3);
  assert(back.y == 4);

  let skipped: Point =
    decode("{\"x\":3,\"extra\":{\"nested\":[1,2,{\"deep\":null}]},\"y\":4}");
  assert(skipped.x == 3);
  assert(skipped.y == 4);

  let empty: Empty = decode("{}");
  let _ = empty;
  let empty_value = Empty {};
  assert_eq!(encode(&empty_value).as_str(), "{}");

  let marker: Marker = decode("null");
  let _ = marker;
  let marker_value = Marker {};
  assert_eq!(encode(&marker_value).as_str(), "null");

  let pair = Pair { first: 1, second: 2 };
  assert_eq!(encode(&pair).as_str(), "[1,2]");
  let pair_back: Pair = decode("[1,2]");
  assert(pair_back.first == 1);
  assert(pair_back.second == 2);

  let pair_few = expect_decode_error::<Pair>("[1]");
  assert(pair_few.kind() == ErrorKind::Syntax);
  assert_message(&pair_few, "tuple struct has too few elements");
  let pair_many = expect_decode_error::<Pair>("[1,2,3]");
  assert(pair_many.kind() == ErrorKind::Syntax);
  assert_message(&pair_many, "tuple struct has too many elements");
}

@test
func json_named_structs_diagnose_field_errors() {
  let missing = expect_decode_error::<Point>("{\"x\":1}");
  assert(missing.kind() == ErrorKind::MissingField);
  assert_path(&missing, ".y");
  assert_message(&missing, "missing field \"y\" in struct \"Point\"");

  let duplicate = expect_decode_error::<Point>("{\"x\":1,\"x\":2,\"y\":3}");
  assert(duplicate.kind() == ErrorKind::DuplicateField);
  assert_path(&duplicate, ".x");
  assert_message(&duplicate, "duplicate field \"x\" in struct \"Point\"");

  let wrong_type = expect_decode_error::<Point>("{\"x\":1,\"y\":\"bad\"}");
  assert(wrong_type.kind() == ErrorKind::TypeMismatch);
  assert_path(&wrong_type, ".y");

  let unknown = expect_decode_error::<Strict>("{\"extra\":1}");
  assert(unknown.kind() == ErrorKind::UnknownField);
  assert_path(&unknown, ".extra");
  assert_message(&unknown, "unknown field \"extra\" in struct \"Strict\"");

  let bad_skip = expect_decode_error::<Point>("{\"x\":1,\"extra\":[1,],\"y\":2}");
  assert(bad_skip.kind() == ErrorKind::Syntax);

  let wrong_struct_shape = expect_decode_error::<Point>("[]");
  assert(wrong_struct_shape.kind() == ErrorKind::TypeMismatch);

  let missing_identity = expect_decode_error::<Strict>("{}");
  assert(missing_identity.kind() == ErrorKind::MissingField);
  assert_message(
    &missing_identity,
    "missing field \"required\" in struct \"Strict\"",
  );
}

@test
func json_enum_variants_cover_all_shapes() {
  let unit = Shape::Unit;
  assert_eq!(encode(&unit).as_str(), "\"Unit\"");
  match decode::<Shape>("\"Unit\"") {
    Shape::Unit => {}
    _ => panic("expected the unit variant"),
  }

  let newtype = Shape::Newtype(7);
  assert_eq!(encode(&newtype).as_str(), "{\"Newtype\":7}");
  match decode::<Shape>("{\"Newtype\":7}") {
    Shape::Newtype(value) => assert(value == 7),
    _ => panic("expected the newtype variant"),
  }

  let tuple = Shape::Tuple(1, 2);
  assert_eq!(encode(&tuple).as_str(), "{\"Tuple\":[1,2]}");
  match decode::<Shape>("{\"Tuple\":[1,2]}") {
    Shape::Tuple(first, second) => {
      assert(first == 1);
      assert(second == 2);
    }
    _ => panic("expected the tuple variant"),
  }

  let named = Shape::Named { a: 3, b: true };
  assert_eq!(encode(&named).as_str(), "{\"Named\":{\"a\":3,\"b\":true}}");
  match decode::<Shape>("{\"Named\":{\"b\":true,\"a\":3}}") {
    Shape::Named { a, b } => {
      assert(a == 3);
      assert(b);
    }
    _ => panic("expected the named variant"),
  }

  let unknown = expect_decode_error::<Shape>("\"Other\"");
  assert(unknown.kind() == ErrorKind::UnknownVariant);
  assert_message(&unknown, "unknown variant \"Other\" for enum \"Shape\"");

  let unit_as_object = expect_decode_error::<Shape>("{\"Unit\":1}");
  assert(unit_as_object.kind() == ErrorKind::TypeMismatch);

  let newtype_as_string = expect_decode_error::<Shape>("\"Newtype\"");
  assert(newtype_as_string.kind() == ErrorKind::TypeMismatch);

  let tuple_as_object = expect_decode_error::<Shape>("{\"Tuple\":{\"a\":1}}");
  assert(tuple_as_object.kind() == ErrorKind::TypeMismatch);

  let named_as_array = expect_decode_error::<Shape>("{\"Named\":[1,2]}");
  assert(named_as_array.kind() == ErrorKind::TypeMismatch);
}

@test
func json_error_paths_include_container_and_variant_segments() {
  let vector_error =
    expect_decode_error::<Vec<Point>>("[{\"x\":1,\"y\":2},{\"x\":3,\"y\":false}]");
  assert(vector_error.kind() == ErrorKind::TypeMismatch);
  assert_path(&vector_error, "[1].y");

  let newtype_error = expect_decode_error::<Shape>("{\"Newtype\":\"bad\"}");
  assert(newtype_error.kind() == ErrorKind::TypeMismatch);
  assert_path(&newtype_error, "::Newtype");

  let tuple_error = expect_decode_error::<Shape>("{\"Tuple\":[1,\"bad\"]}");
  assert(tuple_error.kind() == ErrorKind::TypeMismatch);
  assert_path(&tuple_error, "::Tuple[1]");

  let named_error = expect_decode_error::<Shape>("{\"Named\":{\"a\":\"bad\",\"b\":true}}");
  assert(named_error.kind() == ErrorKind::TypeMismatch);
  assert_path(&named_error, "::Named.a");

  let line_error = expect_decode_error::<Vec<i32>>("[\n  1,\n  \"bad\"\n]");
  assert(line_error.kind() == ErrorKind::TypeMismatch);
  match line_error.line() {
    Option::Some(line) => assert_eq!(line, 3usize),
    Option::None => panic("expected a line number"),
  }
  match line_error.column() {
    Option::Some(column) => assert_eq!(column, 3usize),
    Option::None => panic("expected a column number"),
  }
  assert_path(&line_error, "[1]");
}

@test
func json_limits_cover_collections_depth_keys_and_skip() {
  let mut vector = Vec::<i32>::new();
  vector.push(1);
  vector.push(2);
  let collection_limit = custom_limits(8usize, 1usize, 16usize, 64usize);
  let encode_collection = expect_encode_error_with(&vector, collection_limit);
  assert(encode_collection.kind() == ErrorKind::LengthLimit);

  let decode_collection =
    expect_decode_error_with::<Vec<i32>>("[1,2]", collection_limit);
  assert(decode_collection.kind() == ErrorKind::LengthLimit);

  let empty_ok: Vec<i32> = decode_with("[]", collection_limit);
  assert(empty_ok.is_empty());

  let point = Point { x: 1, y: 2 };
  let struct_limit = expect_encode_error_with(&point, collection_limit);
  assert(struct_limit.kind() == ErrorKind::LengthLimit);
  let struct_decode =
    expect_decode_error_with::<Point>("{\"x\":1,\"y\":2}", collection_limit);
  assert(struct_decode.kind() == ErrorKind::LengthLimit);

  let nested_array = [[1i32]];
  let depth_two = custom_limits(2usize, 16usize, 16usize, 64usize);
  let depth_one = custom_limits(1usize, 16usize, 16usize, 64usize);
  assert_eq!(encode_with(&nested_array, depth_two).as_str(), "[[1]]");
  let nested_ok: [[i32; 1]; 1] = decode_with("[[1]]", depth_two);
  assert(nested_ok[0][0] == 1);
  let encode_depth = expect_encode_error_with(&nested_array, depth_one);
  assert(encode_depth.kind() == ErrorKind::DepthLimit);
  let decode_depth = expect_decode_error_with::<[[i32; 1]; 1]>("[[1]]", depth_one);
  assert(decode_depth.kind() == ErrorKind::DepthLimit);

  let tuple_variant = Shape::Tuple(1, 2);
  let encode_variant_depth = expect_encode_error_with(&tuple_variant, depth_one);
  assert(encode_variant_depth.kind() == ErrorKind::DepthLimit);
  let decode_variant_depth =
    expect_decode_error_with::<Shape>("{\"Tuple\":[1,2]}", depth_one);
  assert(decode_variant_depth.kind() == ErrorKind::DepthLimit);

  let key_limit = custom_limits(8usize, 16usize, 2usize, 64usize);
  let mut long_map = BTreeMap::<String, i32>::new();
  long_map.insert(text_value("long"), 1);
  let encode_key = expect_encode_error_with(&long_map, key_limit);
  assert(encode_key.kind() == ErrorKind::LengthLimit);
  let decode_key =
    expect_decode_error_with::<BTreeMap<String, i32>>("{\"long\":1}", key_limit);
  assert(decode_key.kind() == ErrorKind::LengthLimit);

  let skip_limit = custom_limits(8usize, 1usize, 16usize, 64usize);
  let skip_error =
    expect_decode_error_with::<Point>("{\"x\":1,\"extra\":[1,2],\"y\":2}", skip_limit);
  assert(skip_error.kind() == ErrorKind::LengthLimit);

  let skip_depth = custom_limits(1usize, 16usize, 16usize, 64usize);
  let skip_depth_error =
    expect_decode_error_with::<Point>("{\"x\":1,\"extra\":[[1]],\"y\":2}", skip_depth);
  assert(skip_depth_error.kind() == ErrorKind::DepthLimit);
}
