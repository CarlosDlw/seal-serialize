// Integration tests for the public `Deserialize` derive macro, its helper
// attributes, generic declarations, nested derived values, error paths, and
// round-trips with the `Serialize` derive.

use seal_serialize::Deserialize;
use seal_serialize::Error;
use seal_serialize::ErrorKind;
use seal_serialize::Serialize;
use seal_serialize::json;
use std::boxed::Box;
use std::option::Option;
use std::result::Result;
use std::string::String;

@derive(Serialize, Deserialize)
struct Point {
  x: i32,
  y: bool,
}

@derive(Serialize, Deserialize)
struct Empty {}

@derive(Serialize, Deserialize)
struct Inner {
  value: i32,
}

@derive(Serialize, Deserialize)
enum Shape {
  Unit,
  Newtype(String),
  Tuple(i32, bool),
  Named {
    a: i32,
    b: String,
  },
}

@derive(Serialize, Deserialize)
struct Envelope {
  inner: Inner,
  kind: Shape,
}

@derive(Serialize, Deserialize)
struct Pair<T>
  where T: Copy
{
  value: T,
}

@derive(Serialize, Deserialize)
struct Fixed<const N: usize> {
  values: [i32; N],
}

@derive(Deserialize)
struct DefaultGeneric<T>
  where T: Copy
{
  @default_value
  value: T,
  flag: bool,
}

@derive(Serialize, Deserialize)
struct Chain<'a> {
  value: i32,
  next: Option<Box<Chain<'a>>>,
}

@derive(Serialize, Deserialize)
@rename_all("snake_case")
struct Config {
  firstValue: i32,
  @rename("explicit")
  lastValue: i32,
  @alias("oldVal")
  @alias("legacyVal")
  thirdValue: i32,
  @skip
  secret: i32,
  @skip_deserializing
  transient: i32,
  child: Inner,
}

@derive(Serialize, Deserialize)
struct SkipSerializing {
  @skip_serializing
  value: i32,
  label: i32,
}

@derive(Serialize, Deserialize)
struct SkipSerializingDefault {
  @skip_serializing
  @default_value
  value: i32,
  label: i32,
}

@derive(Serialize, Deserialize)
@deny_unknown_fields
struct Strict {
  required: i32,
  @default_value
  optional: i32,
}

@derive(Deserialize)
@deny_unknown_fields
struct StrictSkipped {
  @skip
  hidden: i32,
  shown: i32,
}

@derive(Serialize, Deserialize)
struct Defaults {
  required: i32,
  @default_value
  retries: u32,
  @default_value
  name: String,
}

@derive(Deserialize)
struct Loose {
  known: i32,
}

@derive(Serialize, Deserialize)
@rename_all("camelCase")
struct CamelAccept {
  user_id: i32,
  HTTPServer2Value: i32,
}

@derive(Serialize, Deserialize)
@rename_all("snake_case")
enum Event {
  UnitVariant,
  @rename("custom")
  @alias("renamed")
  Newtype(String),
  @alias("pair")
  TupleValue(i32, bool),
  NamedValue {
    @rename("full_name")
    fullName: i32,
    @alias("enabled")
    active: bool,
    @default_value
    note: String,
  },
}

@derive(Deserialize)
enum EmptyEnum {}

@derive(Deserialize)
@deny_unknown_fields
enum StrictEnum {
  Named { value: i32 },
  Empty {},
}

@derive(Serialize, Deserialize)
enum SkippedVariant {
  Payload {
    @skip
    hidden: i32,
    @skip_deserializing
    transient: bool,
    @default_value
    optional: i32,
    value: i32,
  },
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

func decode<T: Deserialize>(text: *str) -> T {
  match json::from_str::<T>(text) {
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

func text(value: *str) -> String {
  match String::from_str(value) {
    Result::Ok(owned) => owned,
    Result::Err(_) => panic("string allocation failed"),
  }
}

@test
func derive_deserialize_roundtrips_named_and_empty_structs() {
  let point: Point = decode("{\"y\":true,\"x\":1}");
  assert(point.x == 1);
  assert(point.y);
  assert_eq!(encode(&point).as_str(), "{\"x\":1,\"y\":true}");

  let empty: Empty = decode("{}");
  let _ = empty;
  assert_eq!(encode(&empty).as_str(), "{}");

  let nested: Envelope = decode(
    "{\"kind\":{\"Named\":{\"b\":\"hi\",\"a\":3}},\"inner\":{\"value\":5}}",
  );
  assert(nested.inner.value == 5);
  match nested.kind {
    Shape::Named { a, b } => {
      assert(a == 3);
      assert_eq!(b.as_str(), "hi");
    }
    _ => panic("expected a named variant"),
  }
}

@test
func derive_deserialize_decodes_every_enum_shape_and_alias() {
  match decode::<Shape>("\"Unit\"") {
    Shape::Unit => {}
    _ => panic("expected a unit variant"),
  }
  match decode::<Shape>("{\"Newtype\":\"seven\"}") {
    Shape::Newtype(value) => assert_eq!(value.as_str(), "seven"),
    _ => panic("expected a newtype variant"),
  }
  match decode::<Shape>("{\"Tuple\":[1,true]}") {
    Shape::Tuple(first, second) => {
      assert(first == 1);
      assert(second);
    }
    _ => panic("expected a tuple variant"),
  }
  match decode::<Shape>("{\"Named\":{\"b\":\"x\",\"a\":9}}") {
    Shape::Named { a, b } => {
      assert(a == 9);
      assert_eq!(b.as_str(), "x");
    }
    _ => panic("expected a named variant"),
  }
  match decode::<Event>("{\"pair\":[2,false]}") {
    Event::TupleValue(first, second) => {
      assert(first == 2);
      assert(!second);
    }
    _ => panic("expected a renamed tuple variant"),
  }
  match decode::<Event>("{\"renamed\":\"alias\"}") {
    Event::Newtype(value) => assert_eq!(value.as_str(), "alias"),
    _ => panic("expected aliased newtype variant"),
  }
  match decode::<Event>("{\"named_value\":{\"full_name\":4,\"enabled\":true}}") {
    Event::NamedValue { fullName, active, note } => {
      assert(fullName == 4);
      assert(active);
      assert_eq!(note.as_str(), "");
    }
    _ => panic("expected named variant"),
  }
}

@test
func derive_deserialize_handles_generics_const_and_region_declarations() {
  let pair: Pair<i32> = decode("{\"value\":8}");
  assert(pair.value == 8);
  assert_eq!(encode(&pair).as_str(), "{\"value\":8}");

  let fixed: Fixed<2> = decode("{\"values\":[3,4]}");
  assert(fixed.values[0] == 3);
  assert(fixed.values[1] == 4);
  assert_eq!(encode(&fixed).as_str(), "{\"values\":[3,4]}");

  let defaulted: DefaultGeneric<i32> = decode("{\"flag\":true}");
  assert(defaulted.value == 0);
  assert(defaulted.flag);
  let provided: DefaultGeneric<i32> = decode("{\"value\":9,\"flag\":false}");
  assert(provided.value == 9);

  let chain: Chain<'static> = decode(
    "{\"value\":1,\"next\":{\"value\":2,\"next\":null}}",
  );
  assert(chain.value == 1);
  assert_eq!(
    encode(&chain).as_str(),
    "{\"value\":1,\"next\":{\"value\":2,\"next\":null}}",
  );
  match &chain.next {
    Option::Some(tail) => {
      assert(tail.value == 2);
      assert(tail.next.is_none());
    }
    Option::None => panic("expected a nested chain value"),
  }
}

@test
func derive_deserialize_accepts_aliases_and_ignores_skipped_fields() {
  let config: Config = decode(
    "{\"child\":{\"value\":5},\"secret\":9,\"transient\":8,\"extra\":true,\"third_value\":3,\"explicit\":2,\"first_value\":1}",
  );
  assert(config.firstValue == 1);
  assert(config.lastValue == 2);
  assert(config.thirdValue == 3);
  assert(config.secret == 0);
  assert(config.transient == 0);
  assert(config.child.value == 5);

  let legacy: Config = decode(
    "{\"first_value\":1,\"explicit\":2,\"legacyVal\":3,\"child\":{\"value\":5}}",
  );
  assert(legacy.thirdValue == 3);
  assert(legacy.secret == 0);
  assert(legacy.transient == 0);

  let old: Config = decode(
    "{\"first_value\":1,\"explicit\":2,\"oldVal\":6,\"child\":{\"value\":5}}",
  );
  assert(old.thirdValue == 6);
  assert(old.secret == 0);
  assert(old.transient == 0);

  let strict_skipped: StrictSkipped = decode("{\"hidden\":99,\"shown\":2}");
  assert(strict_skipped.hidden == 0);
  assert(strict_skipped.shown == 2);

  let skipped: SkippedVariant = decode(
    "{\"Payload\":{\"hidden\":99,\"transient\":true,\"value\":4}}",
  );
  match skipped {
    SkippedVariant::Payload { hidden, transient, optional, value } => {
      assert(hidden == 0);
      assert(!transient);
      assert(optional == 0);
      assert(value == 4);
    }
  }
  assert_eq!(
    encode(&skipped).as_str(),
    "{\"Payload\":{\"transient\":false,\"optional\":0,\"value\":4}}",
  );
}

@test
func derive_deserialize_uses_defaults_and_handles_skip_serializing() {
  let defaults: Defaults = decode("{\"required\":7}");
  assert(defaults.required == 7);
  assert(defaults.retries == 0u32);
  assert_eq!(defaults.name.as_str(), "");

  let provided: Defaults = decode(
    "{\"name\":\"custom\",\"retries\":3,\"required\":7}",
  );
  assert(provided.retries == 3u32);
  assert_eq!(provided.name.as_str(), "custom");

  let strict: Strict = decode("{\"required\":5}");
  assert(strict.required == 5);
  assert(strict.optional == 0);

  let skipped_default: SkipSerializingDefault = decode("{\"label\":4}");
  assert(skipped_default.value == 0);
  assert(skipped_default.label == 4);
  assert_eq!(encode(&skipped_default).as_str(), "{\"label\":4}");

  let skipped_error = expect_decode_error::<SkipSerializing>("{\"label\":4}");
  assert(skipped_error.kind() == ErrorKind::MissingField);
  assert_message(
    &skipped_error,
    "missing field \"value\" in struct \"SkipSerializing\"",
  );
}

@test
func derive_deserialize_skips_unknown_fields_unless_denied() {
  let loose: Loose = decode("{\"extra\":[1,2],\"known\":5}");
  assert(loose.known == 5);

  let malformed = expect_decode_error::<Loose>("{\"extra\":[1,],\"known\":5}");
  assert(malformed.kind() == ErrorKind::Syntax);

  let unknown = expect_decode_error::<Strict>("{\"required\":1,\"extra\":2}");
  assert(unknown.kind() == ErrorKind::UnknownField);
  assert_path(&unknown, ".extra");
  assert_message(
    &unknown,
    "unknown field \"extra\" in struct \"Strict\"",
  );

  let variant_unknown = expect_decode_error::<StrictEnum>(
    "{\"Named\":{\"value\":1,\"extra\":2}}",
  );
  assert(variant_unknown.kind() == ErrorKind::UnknownField);
  assert_path(&variant_unknown, "::Named.extra");
  assert_message(
    &variant_unknown,
    "unknown field \"extra\" in struct \"StrictEnum::Named\"",
  );

  let strict_skipped = expect_decode_error::<StrictSkipped>(
    "{\"shown\":2,\"extra\":1}",
  );
  assert(strict_skipped.kind() == ErrorKind::UnknownField);
}

@test
func derive_deserialize_reports_missing_duplicate_and_alias_errors() {
  let missing = expect_decode_error::<Point>("{\"x\":1}");
  assert(missing.kind() == ErrorKind::MissingField);
  assert_path(&missing, ".y");
  assert_message(&missing, "missing field \"y\" in struct \"Point\"");

  let duplicate = expect_decode_error::<Point>(
    "{\"x\":1,\"x\":2,\"y\":true}",
  );
  assert(duplicate.kind() == ErrorKind::DuplicateField);
  assert_path(&duplicate, ".x");
  assert_message(&duplicate, "duplicate field \"x\" in struct \"Point\"");

  let duplicate_alias = expect_decode_error::<Config>(
    "{\"first_value\":1,\"explicit\":2,\"third_value\":3,\"oldVal\":4,\"child\":{\"value\":5}}",
  );
  assert(duplicate_alias.kind() == ErrorKind::DuplicateField);
  assert_path(&duplicate_alias, ".oldVal");
  assert_message(
    &duplicate_alias,
    "duplicate field \"third_value\" in struct \"Config\"",
  );

  let duplicate_canonical = expect_decode_error::<Config>(
    "{\"first_value\":1,\"explicit\":2,\"oldVal\":3,\"third_value\":4,\"child\":{\"value\":5}}",
  );
  assert(duplicate_canonical.kind() == ErrorKind::DuplicateField);

  let duplicate_skipped = expect_decode_error::<Config>(
    "{\"first_value\":1,\"explicit\":2,\"third_value\":3,\"secret\":4,\"secret\":5,\"child\":{\"value\":5}}",
  );
  assert(duplicate_skipped.kind() == ErrorKind::DuplicateField);

  let duplicate_named_variant = expect_decode_error::<Event>(
    "{\"named_value\":{\"full_name\":4,\"active\":true,\"enabled\":false}}",
  );
  assert(duplicate_named_variant.kind() == ErrorKind::DuplicateField);
  assert_path(&duplicate_named_variant, "::named_value.enabled");

  let missing_variant = expect_decode_error::<Event>(
    "{\"named_value\":{\"active\":true}}",
  );
  assert(missing_variant.kind() == ErrorKind::MissingField);
  assert_message(
    &missing_variant,
    "missing field \"full_name\" in struct \"Event::NamedValue\"",
  );

  let missing_generic = expect_decode_error::<DefaultGeneric<i32>>("{}");
  assert(missing_generic.kind() == ErrorKind::MissingField);
  assert_message(
    &missing_generic,
    "missing field \"flag\" in struct \"DefaultGeneric\"",
  );
}

@test
func derive_deserialize_reports_enum_shape_variant_and_nested_errors() {
  let unknown = expect_decode_error::<Shape>("\"Other\"");
  assert(unknown.kind() == ErrorKind::UnknownVariant);
  assert_message(
    &unknown,
    "unknown variant \"Other\" for enum \"Shape\"",
  );

  let empty_enum = expect_decode_error::<EmptyEnum>("\"Anything\"");
  assert(empty_enum.kind() == ErrorKind::UnknownVariant);

  let unit_as_object = expect_decode_error::<Shape>("{\"Unit\":1}");
  assert(unit_as_object.kind() == ErrorKind::TypeMismatch);

  let newtype_as_string = expect_decode_error::<Shape>("\"Newtype\"");
  assert(newtype_as_string.kind() == ErrorKind::TypeMismatch);

  let named_as_array = expect_decode_error::<Shape>(
    "{\"Named\":[1,2]}",
  );
  assert(named_as_array.kind() == ErrorKind::TypeMismatch);

  let tuple_few = expect_decode_error::<Shape>("{\"Tuple\":[1]}");
  assert(tuple_few.kind() == ErrorKind::Syntax);
  assert_message(&tuple_few, "tuple variant has too few elements");

  let tuple_many = expect_decode_error::<Shape>(
    "{\"Tuple\":[1,true,false]}",
  );
  assert(tuple_many.kind() == ErrorKind::Syntax);
  assert_message(&tuple_many, "tuple has too many elements");

  let nested_type = expect_decode_error::<Envelope>(
    "{\"inner\":{\"value\":\"bad\"},\"kind\":\"Unit\"}",
  );
  assert(nested_type.kind() == ErrorKind::TypeMismatch);
  assert_path(&nested_type, ".inner.value");
}

@test
func derive_deserialize_roundtrips_with_serialize_helpers() {
  let camel: CamelAccept = decode(
    "{\"httpServer2Value\":2,\"userId\":1}",
  );
  assert(camel.user_id == 1);
  assert(camel.HTTPServer2Value == 2);
  assert_eq!(encode(&camel).as_str(), "{\"userId\":1,\"httpServer2Value\":2}");

  let event: Event = decode(
    "{\"named_value\":{\"full_name\":6,\"active\":true,\"note\":\"ok\"}}",
  );
  assert_eq!(
    encode(&event).as_str(),
    "{\"named_value\":{\"full_name\":6,\"active\":true,\"note\":\"ok\"}}",
  );

  let point = Point { x: 2, y: false };
  let encoded = encode(&point);
  let roundtrip: Point = decode(encoded.as_str());
  assert(roundtrip.x == 2);
  assert(!roundtrip.y);

  let config = Config {
    firstValue: 1,
    lastValue: 2,
    thirdValue: 3,
    secret: 4,
    transient: 0,
    child: Inner { value: 5 },
  };
  let config_encoded = encode(&config);
  assert_eq!(
    config_encoded.as_str(),
    "{\"first_value\":1,\"explicit\":2,\"third_value\":3,\"transient\":0,\"child\":{\"value\":5}}",
  );
  let config_back: Config = decode(config_encoded.as_str());
  assert(config_back.firstValue == 1);
  assert(config_back.lastValue == 2);
  assert(config_back.thirdValue == 3);
  assert(config_back.secret == 0);
  assert(config_back.transient == 0);
  assert(config_back.child.value == 5);
}
