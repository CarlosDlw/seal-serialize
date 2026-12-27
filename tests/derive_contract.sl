// Integration tests for the derive contract: consumer-style imports, combined
// derives and helper coexistence, all rename rules, generic default
// predicates, empty declarations, and cross-helper round-trips.

use seal_serialize::Deserialize;
use seal_serialize::Error;
use seal_serialize::ErrorKind;
use seal_serialize::Serialize;
use seal_serialize::json;
use std::result::Result;
use std::string::String;

@derive(Default, Serialize, Deserialize)
@rename_all("snake_case")
@deny_unknown_fields
struct ContractRecord {
  firstValue: i32,
  @rename("explicit")
  @alias("legacyExplicit")
  secondValue: i32,
  @skip
  secret: i32,
  @skip_serializing
  @default_value
  transient: i32,
  @skip_deserializing
  writeOnly: bool,
}

@derive(Default, Serialize, Deserialize)
@rename_all("kebab-case")
enum ContractMode {
  @default
  Automatic,
  @rename("custom")
  @alias("legacy-mode")
  Manual {
    @rename("retry_count")
    @alias("retries")
    @default_value
    retryCount: i32,
  },
}

@derive(Default, Serialize, Deserialize)
struct GenericRecord<T>
  where T: Copy
{
  @default_value
  value: T,
  @skip_deserializing
  mirror: T,
  flag: bool,
}

@derive(Default, Serialize, Deserialize)
struct EmptyRecord {}

@derive(Serialize, Deserialize)
enum EmptyRecordEnum {}

@derive(Serialize, Deserialize)
@rename_all("lowercase")
struct RenameLower {
  HTTPServer2Value: i32,
  user_id: i32,
}

@derive(Serialize, Deserialize)
@rename_all("UPPERCASE")
struct RenameUpper {
  HTTPServer2Value: i32,
  user_id: i32,
}

@derive(Serialize, Deserialize)
@rename_all("snake_case")
struct RenameSnake {
  HTTPServer2Value: i32,
  user_id: i32,
}

@derive(Serialize, Deserialize)
@rename_all("SCREAMING_SNAKE_CASE")
struct RenameScreamingSnake {
  HTTPServer2Value: i32,
  user_id: i32,
}

@derive(Serialize, Deserialize)
@rename_all("camelCase")
struct RenameCamel {
  HTTPServer2Value: i32,
  user_id: i32,
}

@derive(Serialize, Deserialize)
@rename_all("PascalCase")
struct RenamePascal {
  HTTPServer2Value: i32,
  user_id: i32,
}

@derive(Serialize, Deserialize)
@rename_all("kebab-case")
struct RenameKebab {
  HTTPServer2Value: i32,
  user_id: i32,
}

@derive(Serialize, Deserialize)
@rename_all("SCREAMING-KEBAB-CASE")
struct RenameScreamingKebab {
  HTTPServer2Value: i32,
  user_id: i32,
}

func encode<T: Serialize + ?Sized>(value: *T) -> String {
  match json::to_string(value) {
    Result::Ok(text) => text,
    Result::Err(error) => {
      let message = format!("error: {}", error);
      panic(message.as_str())
    }
  }
}

func decode<T: Deserialize>(text: *str) -> T {
  match json::from_str::<T>(text) {
    Result::Ok(value) => value,
    Result::Err(error) => {
      let message = format!("error: {}", error);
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

func encode_and_decode<T: Serialize + Deserialize>(value: *T) -> String {
  let encoded = encode(value);
  let decoded: T = decode(encoded.as_str());
  encode(&decoded)
}

@test
func derive_contract_combines_default_serialize_and_deserialize_helpers() {
  let record = ContractRecord {
    firstValue: 1,
    secondValue: 2,
    secret: 9,
    transient: 7,
    writeOnly: true,
  };
  assert_eq!(
    encode(&record).as_str(),
    "{\"first_value\":1,\"explicit\":2,\"write_only\":true}",
  );

  let decoded: ContractRecord = decode(
    "{\"first_value\":1,\"legacyExplicit\":2,\"secret\":9,\"transient\":7,\"write_only\":true}",
  );
  assert(decoded.firstValue == 1);
  assert(decoded.secondValue == 2);
  assert(decoded.secret == 0);
  assert(decoded.transient == 7);
  assert(!decoded.writeOnly);
  assert_eq!(
    encode(&decoded).as_str(),
    "{\"first_value\":1,\"explicit\":2,\"write_only\":false}",
  );

  let defaulted: ContractRecord = decode("{\"first_value\":3,\"explicit\":4}");
  assert(defaulted.firstValue == 3);
  assert(defaulted.secondValue == 4);
  assert(defaulted.secret == 0);
  assert(defaulted.transient == 0);
  assert(!defaulted.writeOnly);
  assert_eq!(
    encode(&defaulted).as_str(),
    "{\"first_value\":3,\"explicit\":4,\"write_only\":false}",
  );

  let duplicate = expect_decode_error::<ContractRecord>(
    "{\"first_value\":1,\"explicit\":2,\"legacyExplicit\":3}",
  );
  assert(duplicate.kind() == ErrorKind::DuplicateField);

  let unknown = expect_decode_error::<ContractRecord>(
    "{\"first_value\":1,\"explicit\":2,\"unknown\":3}",
  );
  assert(unknown.kind() == ErrorKind::UnknownField);

  let defaults = ContractRecord::default();
  assert(defaults.firstValue == 0);
  assert(defaults.secondValue == 0);
  assert(defaults.secret == 0);
  assert(defaults.transient == 0);
  assert(!defaults.writeOnly);

  match ContractMode::default() {
    ContractMode::Automatic => {}
    _ => panic("ContractMode::default must select Automatic"),
  }
  let automatic = ContractMode::Automatic;
  assert_eq!(encode(&automatic).as_str(), "\"automatic\"");
  let manual = ContractMode::Manual { retryCount: 5 };
  assert_eq!(
    encode(&manual).as_str(),
    "{\"custom\":{\"retry_count\":5}}",
  );
  let aliased: ContractMode = decode("{\"legacy-mode\":{\"retries\":6}}");
  match aliased {
    ContractMode::Manual { retryCount } => assert(retryCount == 6),
    _ => panic("expected the aliased Manual variant"),
  }
  let defaulted_variant: ContractMode = decode("{\"custom\":{}}");
  match defaulted_variant {
    ContractMode::Manual { retryCount } => assert(retryCount == 0),
    _ => panic("expected the defaulted Manual variant"),
  }
}

@test
func derive_contract_roundtrips_every_rename_case() {
  let lower = RenameLower { HTTPServer2Value: 1, user_id: 2 };
  assert_eq!(
    encode_and_decode(&lower).as_str(),
    "{\"httpserver2value\":1,\"user_id\":2}",
  );
  let upper = RenameUpper { HTTPServer2Value: 1, user_id: 2 };
  assert_eq!(
    encode_and_decode(&upper).as_str(),
    "{\"HTTPSERVER2VALUE\":1,\"USER_ID\":2}",
  );
  let snake = RenameSnake { HTTPServer2Value: 1, user_id: 2 };
  assert_eq!(
    encode_and_decode(&snake).as_str(),
    "{\"http_server2_value\":1,\"user_id\":2}",
  );
  let screaming = RenameScreamingSnake { HTTPServer2Value: 1, user_id: 2 };
  assert_eq!(
    encode_and_decode(&screaming).as_str(),
    "{\"HTTP_SERVER2_VALUE\":1,\"USER_ID\":2}",
  );
  let camel = RenameCamel { HTTPServer2Value: 1, user_id: 2 };
  assert_eq!(
    encode_and_decode(&camel).as_str(),
    "{\"httpServer2Value\":1,\"userId\":2}",
  );
  let pascal = RenamePascal { HTTPServer2Value: 1, user_id: 2 };
  assert_eq!(
    encode_and_decode(&pascal).as_str(),
    "{\"HttpServer2Value\":1,\"UserId\":2}",
  );
  let kebab = RenameKebab { HTTPServer2Value: 1, user_id: 2 };
  assert_eq!(
    encode_and_decode(&kebab).as_str(),
    "{\"http-server2-value\":1,\"user-id\":2}",
  );
  let screaming_kebab = RenameScreamingKebab { HTTPServer2Value: 1, user_id: 2 };
  assert_eq!(
    encode_and_decode(&screaming_kebab).as_str(),
    "{\"HTTP-SERVER2-VALUE\":1,\"USER-ID\":2}",
  );
}

@test
func derive_contract_handles_generic_default_predicates() {
  let defaults = GenericRecord::<i32>::default();
  assert(defaults.value == 0);
  assert(defaults.mirror == 0);
  assert(!defaults.flag);
  assert_eq!(
    encode(&defaults).as_str(),
    "{\"value\":0,\"mirror\":0,\"flag\":false}",
  );

  let decoded: GenericRecord<i32> = decode("{\"value\":4,\"flag\":true}");
  assert(decoded.value == 4);
  assert(decoded.mirror == 0);
  assert(decoded.flag);
  assert_eq!(
    encode(&decoded).as_str(),
    "{\"value\":4,\"mirror\":0,\"flag\":true}",
  );

  let skipped_input: GenericRecord<i32> = decode(
    "{\"value\":5,\"mirror\":99,\"flag\":false}",
  );
  assert(skipped_input.value == 5);
  assert(skipped_input.mirror == 0);
  assert(!skipped_input.flag);
  assert_eq!(
    encode_and_decode(&skipped_input).as_str(),
    "{\"value\":5,\"mirror\":0,\"flag\":false}",
  );
}

@test
func derive_contract_handles_empty_structs_and_enums() {
  let empty = EmptyRecord::default();
  assert_eq!(encode(&empty).as_str(), "{}");
  let decoded: EmptyRecord = decode("{}");
  assert_eq!(encode(&decoded).as_str(), "{}");

  let error = expect_decode_error::<EmptyRecordEnum>("\"Anything\"");
  assert(error.kind() == ErrorKind::UnknownVariant);
}
