// Integration tests for the public `Serialize` derive macro, its helper
// attributes, generic declarations, nested types, and every enum variant shape.

use seal_serialize::Serialize;
use seal_serialize::json;
use std::result::Result;
use std::string::String;

@derive(Serialize)
struct Point {
  x: i32,
  y: bool,
}

@derive(Serialize)
struct Empty {}

@derive(Serialize)
struct Inner {
  value: i32,
}

@derive(Serialize)
enum Shape {
  Unit,
  Newtype(String),
  Tuple(i32, bool),
  Named {
    a: i32,
    b: String,
  },
}

@derive(Serialize)
struct Envelope {
  inner: Inner,
  kind: Shape,
}

@derive(Serialize)
struct Pair<T>
  where T: Copy
{
  value: T,
}

@derive(Serialize)
struct Fixed<const N: usize> {
  values: [i32; N],
}

@derive(Serialize)
struct Borrowed<'a> {
  value: *'a i32,
}

@derive(Serialize)
@rename_all("snake_case")
struct Config {
  firstValue: i32,
  @rename("explicit")
  lastValue: i32,
  @skip
  secret: i32,
  @skip_serializing
  transient: i32,
  child: Inner,
}

@derive(Serialize)
struct Hidden {
  @skip
  first: i32,
  @skip_serializing
  second: i32,
}

@derive(Serialize)
struct Escaped {
  @rename("caf\u{e9}")
  value: i32,
}

@derive(Serialize)
@rename_all("lowercase")
struct LowerName {
  HTTPServer2Value: i32,
  user_id: i32,
}

@derive(Serialize)
@rename_all("UPPERCASE")
struct UpperName {
  HTTPServer2Value: i32,
  user_id: i32,
}

@derive(Serialize)
@rename_all("snake_case")
struct SnakeName {
  HTTPServer2Value: i32,
  user_id: i32,
}

@derive(Serialize)
@rename_all("SCREAMING_SNAKE_CASE")
struct ScreamingSnakeName {
  HTTPServer2Value: i32,
  user_id: i32,
}

@derive(Serialize)
@rename_all("camelCase")
struct CamelName {
  HTTPServer2Value: i32,
  user_id: i32,
}

@derive(Serialize)
@rename_all("PascalCase")
struct PascalName {
  HTTPServer2Value: i32,
  user_id: i32,
}

@derive(Serialize)
@rename_all("kebab-case")
struct KebabName {
  HTTPServer2Value: i32,
  user_id: i32,
}

@derive(Serialize)
@rename_all("SCREAMING-KEBAB-CASE")
struct ScreamingKebabName {
  HTTPServer2Value: i32,
  user_id: i32,
}

@derive(Serialize)
@rename_all("snake_case")
struct Accented {
  caféName: i32,
}

@derive(Serialize)
@rename_all("kebab-case")
enum Event {
  UnitVariant,
  @rename("custom")
  Newtype(String),
  TupleValue(i32, bool),
  NamedValue {
    @rename("full_name")
    fullName: i32,
    @skip_serializing
    hidden: bool,
  },
}

@derive(Serialize)
enum EmptyEnum {}

func text(value: *str) -> String {
  match String::from_str(value) {
    Result::Ok(owned) => owned,
    Result::Err(_) => panic("string allocation failed"),
  }
}

func encode<T: Serialize + ?Sized>(value: *T) -> String {
  match json::to_string(value) {
    Result::Ok(encoded) => encoded,
    Result::Err(_) => panic("encode failed"),
  }
}

func encode_borrowed<'a>(value: *'a i32) -> String {
  let borrowed: Borrowed<'a> = Borrowed { value: value };
  encode(&borrowed)
}

@test
func derive_structs_encode_named_and_empty_shapes() {
  let point = Point { x: 1, y: true };
  assert_eq!(encode(&point).as_str(), "{\"x\":1,\"y\":true}");
  let empty = Empty {};
  assert_eq!(encode(&empty).as_str(), "{}");
}

@test
func derive_enum_variants_encode_every_shape() {
  let unit = Shape::Unit;
  assert_eq!(encode(&unit).as_str(), "\"Unit\"");
  let newtype = Shape::Newtype(text("hi"));
  assert_eq!(encode(&newtype).as_str(), "{\"Newtype\":\"hi\"}");
  let tuple = Shape::Tuple(1, true);
  assert_eq!(encode(&tuple).as_str(), "{\"Tuple\":[1,true]}");
  let named = Shape::Named { a: 2, b: text("x") };
  assert_eq!(encode(&named).as_str(), "{\"Named\":{\"a\":2,\"b\":\"x\"}}");
}

@test
func derive_nested_types_encode_through_outer_field() {
  let envelope = Envelope {
    inner: Inner { value: 5 },
    kind: Shape::Named { a: 7, b: text("nested") },
  };
  assert_eq!(
    encode(&envelope).as_str(),
    "{\"inner\":{\"value\":5},\"kind\":{\"Named\":{\"a\":7,\"b\":\"nested\"}}}",
  );
}

@test
func derive_generics_keep_bounds_const_and_region_parameters() {
  let pair = Pair { value: 7 };
  assert_eq!(encode(&pair).as_str(), "{\"value\":7}");
  let fixed: Fixed<2> = Fixed { values: [3, 4] };
  assert_eq!(encode(&fixed).as_str(), "{\"values\":[3,4]}");
  let number = 9;
  assert_eq!(encode_borrowed(&number).as_str(), "{\"value\":9}");
}

@test
func derive_helpers_rename_skip_and_ignore_fields() {
  let config = Config {
    firstValue: 1,
    lastValue: 2,
    secret: 3,
    transient: 4,
    child: Inner { value: 5 },
  };
  assert_eq!(
    encode(&config).as_str(),
    "{\"first_value\":1,\"explicit\":2,\"child\":{\"value\":5}}",
  );
  let hidden = Hidden { first: 1, second: 2 };
  assert_eq!(encode(&hidden).as_str(), "{}");
  let escaped = Escaped { value: 3 };
  assert_eq!(encode(&escaped).as_str(), "{\"café\":3}");
}

@test
func derive_rename_all_covers_all_eight_cases() {
  let lower = LowerName { HTTPServer2Value: 1, user_id: 2 };
  assert_eq!(
    encode(&lower).as_str(),
    "{\"httpserver2value\":1,\"user_id\":2}",
  );
  let upper = UpperName { HTTPServer2Value: 1, user_id: 2 };
  assert_eq!(
    encode(&upper).as_str(),
    "{\"HTTPSERVER2VALUE\":1,\"USER_ID\":2}",
  );
  let snake = SnakeName { HTTPServer2Value: 1, user_id: 2 };
  assert_eq!(
    encode(&snake).as_str(),
    "{\"http_server2_value\":1,\"user_id\":2}",
  );
  let screaming = ScreamingSnakeName { HTTPServer2Value: 1, user_id: 2 };
  assert_eq!(
    encode(&screaming).as_str(),
    "{\"HTTP_SERVER2_VALUE\":1,\"USER_ID\":2}",
  );
  let camel = CamelName { HTTPServer2Value: 1, user_id: 2 };
  assert_eq!(
    encode(&camel).as_str(),
    "{\"httpServer2Value\":1,\"userId\":2}",
  );
  let pascal = PascalName { HTTPServer2Value: 1, user_id: 2 };
  assert_eq!(
    encode(&pascal).as_str(),
    "{\"HttpServer2Value\":1,\"UserId\":2}",
  );
  let kebab = KebabName { HTTPServer2Value: 1, user_id: 2 };
  assert_eq!(
    encode(&kebab).as_str(),
    "{\"http-server2-value\":1,\"user-id\":2}",
  );
  let screaming_kebab = ScreamingKebabName { HTTPServer2Value: 1, user_id: 2 };
  assert_eq!(
    encode(&screaming_kebab).as_str(),
    "{\"HTTP-SERVER2-VALUE\":1,\"USER-ID\":2}",
  );
}

@test
func derive_rename_all_preserves_non_ascii_scalars() {
  let accented = Accented { caféName: 4 };
  assert_eq!(encode(&accented).as_str(), "{\"café_name\":4}");
}

@test
func derive_enum_helpers_rename_variants_and_fields() {
  let unit = Event::UnitVariant;
  assert_eq!(encode(&unit).as_str(), "\"unit-variant\"");
  let newtype = Event::Newtype(text("payload"));
  assert_eq!(encode(&newtype).as_str(), "{\"custom\":\"payload\"}");
  let tuple = Event::TupleValue(1, true);
  assert_eq!(encode(&tuple).as_str(), "{\"tuple-value\":[1,true]}");
  let named = Event::NamedValue { fullName: 7, hidden: true };
  assert_eq!(
    encode(&named).as_str(),
    "{\"named-value\":{\"full_name\":7}}",
  );
}

@test
func derive_empty_enum_impl_compiles() {
  assert(true);
}
