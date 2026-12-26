// Integration tests for strict JSON scalar encoding and decoding. They use
// only the public package API through the consumer alias.

use seal_serialize::Deserialize;
use seal_serialize::Error;
use seal_serialize::ErrorKind;
use seal_serialize::Limits;
use seal_serialize::Serialize;
use seal_serialize::json;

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

func encode_copy<T: Serialize + Copy>(value: T) -> String {
  let local = value;
  encode(&local)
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

func expect_encode_error<T: Serialize + ?Sized>(value: *T) -> Error {
  match json::to_string(value) {
    Result::Ok(_) => panic("expected an encode error"),
    Result::Err(error) => error,
  }
}

func expect_message(error: *Error, expected: *str) {
  match error.message() {
    Option::Some(text) => assert_eq!(text, expected),
    Option::None => panic("the error must carry a message"),
  }
}

@test
func json_integers_roundtrip_at_boundaries() {
  assert_eq!(encode_copy(i8::MIN).as_str(), "-128");
  assert_eq!(encode_copy(i8::MAX).as_str(), "127");
  assert(decode::<i8>("-128") == i8::MIN);
  assert(decode::<i8>("127") == i8::MAX);

  assert_eq!(encode_copy(i16::MIN).as_str(), "-32768");
  assert(decode::<i16>("32767") == i16::MAX);
  assert_eq!(encode_copy(i32::MIN).as_str(), "-2147483648");
  assert(decode::<i32>("2147483647") == i32::MAX);
  assert_eq!(encode_copy(i64::MIN).as_str(), "-9223372036854775808");
  assert(decode::<i64>("9223372036854775807") == i64::MAX);

  assert_eq!(
    encode_copy(i128::MIN).as_str(),
    "-170141183460469231731687303715884105728",
  );
  assert(decode::<i128>("170141183460469231731687303715884105727") == i128::MAX);
  assert_eq!(
    encode_copy(i128::MAX).as_str(),
    "170141183460469231731687303715884105727",
  );

  assert_eq!(encode_copy(u8::MIN).as_str(), "0");
  assert_eq!(encode_copy(u8::MAX).as_str(), "255");
  assert(decode::<u8>("0") == u8::MIN);
  assert_eq!(encode_copy(u16::MIN).as_str(), "0");
  assert_eq!(encode_copy(u16::MAX).as_str(), "65535");
  assert(decode::<u16>("0") == u16::MIN);
  assert(decode::<u16>("65535") == u16::MAX);
  assert_eq!(encode_copy(u32::MIN).as_str(), "0");
  assert_eq!(encode_copy(u32::MAX).as_str(), "4294967295");
  assert(decode::<u32>("0") == u32::MIN);
  assert(decode::<u32>("4294967295") == u32::MAX);
  assert_eq!(encode_copy(u64::MIN).as_str(), "0");
  assert_eq!(encode_copy(u64::MAX).as_str(), "18446744073709551615");
  assert(decode::<u64>("0") == u64::MIN);
  assert(decode::<u64>("18446744073709551615") == u64::MAX);
  assert_eq!(encode_copy(u128::MIN).as_str(), "0");
  assert_eq!(
    encode_copy(u128::MAX).as_str(),
    "340282366920938463463374607431768211455",
  );
  assert(decode::<u128>("0") == u128::MIN);
  assert(
    decode::<u128>("340282366920938463463374607431768211455") == u128::MAX,
  );

  let isize_min = encode_copy(isize::MIN);
  assert(decode::<isize>(isize_min.as_str()) == isize::MIN);
  let isize_max = encode_copy(isize::MAX);
  assert(decode::<isize>(isize_max.as_str()) == isize::MAX);
  let usize_max = encode_copy(usize::MAX);
  assert(decode::<usize>(usize_max.as_str()) == usize::MAX);
  assert_eq!(encode_copy(0usize).as_str(), "0");
  assert(decode::<usize>("0") == usize::MIN);
}

@test
func json_integers_reject_invalid_syntax_and_ranges() {
  let overflow = expect_decode_error::<i32>("2147483648");
  assert(overflow.kind() == ErrorKind::NumberOutOfRange);
  assert_eq!(overflow.offset(), 0usize);
  expect_message(&overflow, "integer out of range");

  let underflow = expect_decode_error::<i32>("-2147483649");
  assert(underflow.kind() == ErrorKind::NumberOutOfRange);

  let negative = expect_decode_error::<u8>("-1");
  assert(negative.kind() == ErrorKind::NumberOutOfRange);
  let negative_zero = expect_decode_error::<u8>("-0");
  assert(negative_zero.kind() == ErrorKind::NumberOutOfRange);
  let u8_overflow = expect_decode_error::<u8>("256");
  assert(u8_overflow.kind() == ErrorKind::NumberOutOfRange);

  let fraction = expect_decode_error::<i32>("1.0");
  assert(fraction.kind() == ErrorKind::InvalidNumber);
  let exponent = expect_decode_error::<i32>("1e2");
  assert(exponent.kind() == ErrorKind::InvalidNumber);

  let leading = expect_decode_error::<i32>("01");
  assert(leading.kind() == ErrorKind::InvalidNumber);
  assert_eq!(leading.offset(), 1usize);

  let negative_leading = expect_decode_error::<i32>("-01");
  assert(negative_leading.kind() == ErrorKind::InvalidNumber);
  let plus = expect_decode_error::<i32>("+1");
  assert(plus.kind() == ErrorKind::InvalidNumber);
  let dash = expect_decode_error::<i32>("-");
  assert(dash.kind() == ErrorKind::InvalidNumber);
  assert_eq!(dash.offset(), 0usize);
}

func check_f64_roundtrip(value: f64) {
  let text = encode_copy(value);
  let back: f64 = decode(text.as_str());
  assert_eq!(back.to_bits(), value.to_bits());
}

func check_f32_roundtrip(value: f32) {
  let text = encode_copy(value);
  let back: f32 = decode(text.as_str());
  assert_eq!(back.to_bits(), value.to_bits());
}

@test
func json_floats_roundtrip_with_exact_bits() {
  assert_eq!(encode_copy(0.0f64).as_str(), "0");
  assert_eq!(encode_copy(1.5f64).as_str(), "1.5");
  assert_eq!(encode_copy(0.1f64).as_str(), "0.1");
  assert_eq!(encode_copy(-2.5f32).as_str(), "-2.5");

  let f64_values: [f64; 11] = [
    0.0,
    -0.0,
    f64::from_bits(1u64),
    f64::from_bits(0x0010000000000000u64),
    f64::MAX,
    f64::MIN,
    1.0,
    -1.0,
    0.1,
    1e100,
    1e-100,
  ];
  let mut index: usize = 0;
  while index < f64_values.len() {
    check_f64_roundtrip(f64_values[index]);
    index += 1;
  }

  let f32_values: [f32; 10] = [
    0.0,
    -0.0,
    f32::from_bits(1u32),
    f32::from_bits(0x00800000u32),
    f32::MAX,
    f32::MIN,
    1.0,
    -1.0,
    0.1,
    1e30,
  ];
  index = 0;
  while index < f32_values.len() {
    check_f32_roundtrip(f32_values[index]);
    index += 1;
  }

  let negative_zero: f64 = decode("-0.0");
  let expected_negative_zero = f64::from_bits(0x8000000000000000u64);
  assert_eq!(negative_zero.to_bits(), expected_negative_zero.to_bits());
  let negative_zero_integer: f64 = decode("-0");
  assert_eq!(negative_zero_integer.to_bits(), expected_negative_zero.to_bits());

  let underflow: f64 = decode("1e-400");
  assert_eq!(underflow.to_bits(), 0.0f64.to_bits());
  let negative_underflow: f64 = decode("-1e-400");
  assert_eq!(negative_underflow.to_bits(), expected_negative_zero.to_bits());
}

@test
func json_floats_reject_non_finite_and_bad_numbers() {
  let inf = f64::from_bits(0x7ff0000000000000u64);
  let neg_inf = f64::from_bits(0xfff0000000000000u64);
  let nan = f64::from_bits(0x7ff8000000000000u64);
  let error = expect_encode_error(&inf);
  assert(error.kind() == ErrorKind::UnsupportedValue);
  assert(expect_encode_error(&neg_inf).kind() == ErrorKind::UnsupportedValue);
  assert(expect_encode_error(&nan).kind() == ErrorKind::UnsupportedValue);

  let f32_inf = f32::from_bits(0x7f800000u32);
  let f32_nan = f32::from_bits(0x7fc00000u32);
  assert(expect_encode_error(&f32_inf).kind() == ErrorKind::UnsupportedValue);
  assert(expect_encode_error(&f32_nan).kind() == ErrorKind::UnsupportedValue);

  assert(expect_decode_error::<f64>("1e400").kind() == ErrorKind::NumberOutOfRange);
  assert(expect_decode_error::<f64>("-1e400").kind() == ErrorKind::NumberOutOfRange);
  assert(expect_decode_error::<f32>("1e40").kind() == ErrorKind::NumberOutOfRange);
  assert(expect_decode_error::<f64>("NaN").kind() == ErrorKind::InvalidNumber);
  assert(expect_decode_error::<f64>("Infinity").kind() == ErrorKind::InvalidNumber);
  assert(expect_decode_error::<f64>("+1.0").kind() == ErrorKind::InvalidNumber);
  assert(expect_decode_error::<f64>("01.0").kind() == ErrorKind::InvalidNumber);
  assert(expect_decode_error::<f64>(".5").kind() == ErrorKind::InvalidNumber);
  assert(expect_decode_error::<f64>("1.").kind() == ErrorKind::InvalidNumber);
  assert(expect_decode_error::<f64>("1e").kind() == ErrorKind::InvalidNumber);
  assert(expect_decode_error::<f64>("1e+").kind() == ErrorKind::InvalidNumber);
  assert(expect_decode_error::<f64>("1..2").kind() == ErrorKind::InvalidNumber);
}

@test
func json_bool_and_unit_contract() {
  assert_eq!(encode_copy(true).as_str(), "true");
  assert_eq!(encode_copy(false).as_str(), "false");
  assert(decode::<bool>(" true "));
  assert(!decode::<bool>("\nfalse\t"));
  assert_eq!(encode_copy(()).as_str(), "null");
  decode::<()>(" null ");

  let trunc = expect_decode_error::<bool>("tru");
  assert(trunc.kind() == ErrorKind::UnexpectedEnd);
  assert_eq!(trunc.offset(), 3usize);

  let bad = expect_decode_error::<bool>("twue");
  assert(bad.kind() == ErrorKind::InvalidBool);
  assert_eq!(bad.offset(), 1usize);

  let wrong = expect_decode_error::<bool>("True");
  assert(wrong.kind() == ErrorKind::Syntax);
  assert_eq!(wrong.offset(), 0usize);
  let different = expect_decode_error::<bool>("null");
  assert(different.kind() == ErrorKind::TypeMismatch);
  assert_eq!(different.offset(), 0usize);

  let trailing = expect_decode_error::<bool>("true x");
  assert(trailing.kind() == ErrorKind::TrailingData);
  assert_eq!(trailing.offset(), 5usize);
  match trailing.line() {
    Option::Some(value) => assert_eq!(value, 1usize),
    Option::None => panic("a JSON error must carry a line"),
  }
  match trailing.column() {
    Option::Some(value) => assert_eq!(value, 6usize),
    Option::None => panic("a JSON error must carry a column"),
  }
  match trailing.path() {
    Option::Some(_) => panic("a scalar error has no path"),
    Option::None => {}
  }

  assert(expect_decode_error::<()>("false").kind() == ErrorKind::TypeMismatch);
  let bad_null = expect_decode_error::<()>("nulx");
  assert(bad_null.kind() == ErrorKind::Syntax);
  assert_eq!(bad_null.offset(), 3usize);
}

@test
func json_strings_roundtrip_and_escape() {
  assert_eq!(encode("").as_str(), "\"\"");
  let empty: String = decode("\"\"");
  assert_eq!(empty.as_str(), "");
  let spaced: String = decode("  \"abc\"  ");
  assert_eq!(spaced.as_str(), "abc");
  let owned = spaced;
  assert_eq!(encode(&owned).as_str(), "\"abc\"");

  let original = "\"\\/\u{0008}\u{000c}\n\r\t\u{0000}";
  let encoded = encode(original);
  let decoded: String = decode(encoded.as_str());
  assert_eq!(decoded.as_str(), original);
  let all_escapes: String = decode("\"\\\"\\\\\\/\\b\\f\\n\\r\\t\\u0000\"");
  assert_eq!(all_escapes.as_str(), original);

  assert_eq!(encode("\u{001F}").as_str(), "\"\\u001F\"");
  let unicode = "\u{00e9}\u{1F600}";
  let unicode_encoded = encode(unicode);
  assert_eq!(unicode_encoded.as_str(), "\"\u{00e9}\u{1F600}\"");
  let unicode_decoded: String = decode("\"\\u00e9\\uD83D\\uDE00\"");
  assert_eq!(unicode_decoded.as_str(), unicode);

  let mut controls = String::new();
  let mut code: u32 = 0;
  while code < 32u32 {
    match char::try_from(code) {
      Result::Ok(scalar) => controls.push(scalar),
      Result::Err(_) => panic("control code must be a scalar"),
    }
    code += 1;
  }
  let encoded_controls = encode(&controls);
  let bytes = encoded_controls.as_bytes();
  let mut index: usize = 0;
  while index < bytes.len() {
    if bytes[index] < 0x20u8 {
      panic("encoded JSON must not contain a raw control byte");
    }
    index += 1;
  }
  let decoded_controls: String = decode(encoded_controls.as_str());
  assert_eq!(decoded_controls.as_str(), controls.as_str());
}

@test
func json_strings_reject_invalid_content() {
  let unterminated = expect_decode_error::<String>("\"abc");
  assert(unterminated.kind() == ErrorKind::UnexpectedEnd);
  assert_eq!(unterminated.offset(), 4usize);

  let bad_escape = expect_decode_error::<String>("\"a\\x\"");
  assert(bad_escape.kind() == ErrorKind::Syntax);
  assert_eq!(bad_escape.offset(), 3usize);

  let bad_hex = expect_decode_error::<String>("\"\\u12G4\"");
  assert(bad_hex.kind() == ErrorKind::Syntax);
  assert_eq!(bad_hex.offset(), 5usize);

  let lone_high = expect_decode_error::<String>("\"\\uD800\"");
  assert(lone_high.kind() == ErrorKind::InvalidChar);
  assert_eq!(lone_high.offset(), 1usize);

  let lone_low = expect_decode_error::<String>("\"\\uDC00\"");
  assert(lone_low.kind() == ErrorKind::InvalidChar);

  let high_not_low = expect_decode_error::<String>("\"\\uD800x\"");
  assert(high_not_low.kind() == ErrorKind::InvalidChar);

  let raw_control = expect_decode_error::<String>("\"a\nb\"");
  assert(raw_control.kind() == ErrorKind::Syntax);
  assert_eq!(raw_control.offset(), 2usize);

  assert(expect_decode_error::<String>("123").kind() == ErrorKind::TypeMismatch);
}

@test
func json_char_contract() {
  assert_eq!(encode_copy('a').as_str(), "\"a\"");
  assert_eq!(encode_copy('\n').as_str(), "\"\\n\"");
  assert_eq!(encode_copy('"').as_str(), "\"\\\"\"");
  assert_eq!(decode::<char>("\"a\""), 'a');
  assert_eq!(decode::<char>("\"\\u00e9\""), '\u{00e9}');
  assert_eq!(decode::<char>("\"\\uD83D\\uDE00\""), '\u{1F600}');
  assert_eq!(decode::<char>("\"\u{10FFFF}\""), '\u{10FFFF}');
  assert_eq!(decode::<char>("\"\\uDBFF\\uDFFF\""), '\u{10FFFF}');
  assert_eq!(decode::<char>("\"\\u0000\""), '\u{0000}');

  assert(expect_decode_error::<char>("\"\\uD800\\uD800\"").kind() == ErrorKind::InvalidChar);
  assert(expect_decode_error::<char>("\"ab\"").kind() == ErrorKind::InvalidChar);
  assert(expect_decode_error::<char>("\"\"").kind() == ErrorKind::InvalidChar);
  assert(expect_decode_error::<char>("42").kind() == ErrorKind::TypeMismatch);
}

@test
func json_option_contract() {
  let some = Option::Some(42i32);
  assert_eq!(encode(&some).as_str(), "42");
  let none: Option<i32> = Option::None;
  assert_eq!(encode(&none).as_str(), "null");

  match decode::<Option<i32>>("null") {
    Option::None => {}
    Option::Some(_) => panic("null must decode as None"),
  }
  match decode::<Option<i32>>(" 7 ") {
    Option::Some(value) => assert_eq!(value, 7),
    Option::None => panic("7 must decode as Some"),
  }
  match decode::<Option<String>>("\"hi\"") {
    Option::Some(value) => assert_eq!(value.as_str(), "hi"),
    Option::None => panic("a string must decode as Some"),
  }

  let empty = expect_decode_error::<Option<i32>>("");
  assert(empty.kind() == ErrorKind::UnexpectedEnd);
  let malformed_null = expect_decode_error::<Option<i32>>("nul");
  assert(malformed_null.kind() == ErrorKind::UnexpectedEnd);
}

@test
func json_limits_apply_to_strings_and_numbers() {
  let defaults = Limits::new();
  let limits = Limits {
    max_depth: defaults.max_depth,
    max_collection: defaults.max_collection,
    max_string_bytes: 3usize,
    max_number_bytes: 3usize,
  };

  match json::to_string_with("abc", limits) {
    Result::Ok(text) => assert_eq!(text.as_str(), "\"abc\""),
    Result::Err(_) => panic("a string at the limit must encode"),
  }
  let too_long = match json::to_string_with("abcd", limits) {
    Result::Ok(_) => panic("a string over the limit must fail"),
    Result::Err(error) => error,
  };
  assert(too_long.kind() == ErrorKind::LengthLimit);
  assert_eq!(too_long.offset(), 0usize);

  match json::from_str_with::<String>("\"abc\"", limits) {
    Result::Ok(text) => assert_eq!(text.as_str(), "abc"),
    Result::Err(_) => panic("a string at the limit must decode"),
  }
  let decode_too_long = match json::from_str_with::<String>("\"abcd\"", limits) {
    Result::Ok(_) => panic("a string over the limit must fail on decode"),
    Result::Err(error) => error,
  };
  assert(decode_too_long.kind() == ErrorKind::LengthLimit);
  assert_eq!(decode_too_long.offset(), 0usize);

  match json::from_str_with::<String>("\"\\u0041\"", limits) {
    Result::Ok(text) => assert_eq!(text.as_str(), "A"),
    Result::Err(_) => panic("an escaped scalar at the limit must decode"),
  }
  match json::from_str_with::<String>("\"ab\\n\"", limits) {
    Result::Ok(text) => assert_eq!(text.as_str(), "ab\n"),
    Result::Err(_) => panic("an escaped string at the limit must decode"),
  }
  let escaped_too_long = match json::from_str_with::<String>("\"abc\\n\"", limits) {
    Result::Ok(_) => panic("an escaped string over the limit must fail"),
    Result::Err(error) => error,
  };
  assert(escaped_too_long.kind() == ErrorKind::LengthLimit);

  match json::from_str_with::<i32>("123", limits) {
    Result::Ok(value) => assert_eq!(value, 123),
    Result::Err(_) => panic("a number at the limit must decode"),
  }
  match json::from_str_with::<i32>("-12", limits) {
    Result::Ok(value) => assert_eq!(value, -12),
    Result::Err(_) => panic("a negative number at the limit must decode"),
  }
  let number_too_long = match json::from_str_with::<i32>("1234", limits) {
    Result::Ok(_) => panic("a number over the limit must fail"),
    Result::Err(error) => error,
  };
  assert(number_too_long.kind() == ErrorKind::LengthLimit);
  assert_eq!(number_too_long.offset(), 0usize);
  assert(expect_decode_error::<i32>("2147483648").kind() == ErrorKind::NumberOutOfRange);

  let short = 123i32;
  match json::to_string_with(&short, limits) {
    Result::Ok(text) => assert_eq!(text.as_str(), "123"),
    Result::Err(_) => panic("a number at the limit must encode"),
  }
  let long = 1234i32;
  let encode_number_too_long = match json::to_string_with(&long, limits) {
    Result::Ok(_) => panic("a number over the limit must fail on encode"),
    Result::Err(error) => error,
  };
  assert(encode_number_too_long.kind() == ErrorKind::LengthLimit);
  assert_eq!(encode_number_too_long.offset(), 0usize);
  let negative_long = -123i32;
  let encode_negative_too_long = match json::to_string_with(&negative_long, limits) {
    Result::Ok(_) => panic("a signed token over the limit must fail"),
    Result::Err(error) => error,
  };
  assert(encode_negative_too_long.kind() == ErrorKind::LengthLimit);
  let float_at_limit = 1.5f64;
  match json::to_string_with(&float_at_limit, limits) {
    Result::Ok(text) => assert_eq!(text.as_str(), "1.5"),
    Result::Err(_) => panic("a float at the limit must encode"),
  }
  let float_over = 1.25f64;
  let encode_float_too_long = match json::to_string_with(&float_over, limits) {
    Result::Ok(_) => panic("a float over the limit must fail on encode"),
    Result::Err(error) => error,
  };
  assert(encode_float_too_long.kind() == ErrorKind::LengthLimit);
  assert_eq!(encode_float_too_long.offset(), 0usize);

  match json::to_string_with("abc", limits) {
    Result::Ok(_) => {}
    Result::Err(_) => panic("a three-byte string must encode"),
  }
  let small_char = 'a';
  match json::to_string_with(&small_char, limits) {
    Result::Ok(text) => assert_eq!(text.as_str(), "\"a\""),
    Result::Err(_) => panic("a one-byte char must encode"),
  }
  let wide_char = '\u{1F600}';
  let char_too_long = match json::to_string_with(&wide_char, limits) {
    Result::Ok(_) => panic("a four-byte char must exceed max_string_bytes"),
    Result::Err(error) => error,
  };
  assert(char_too_long.kind() == ErrorKind::LengthLimit);
  let decode_char_too_long = match json::from_str_with::<char>("\"\u{1F600}\"", limits) {
    Result::Ok(_) => panic("a decoded four-byte char must exceed max_string_bytes"),
    Result::Err(error) => error,
  };
  assert(decode_char_too_long.kind() == ErrorKind::LengthLimit);

  let defaults = Limits::new();
  let zero_depth = Limits {
    max_depth: 0usize,
    max_collection: defaults.max_collection,
    max_string_bytes: defaults.max_string_bytes,
    max_number_bytes: defaults.max_number_bytes,
  };
  let scalar = 42i32;
  match json::to_string_with(&scalar, zero_depth) {
    Result::Ok(text) => assert_eq!(text.as_str(), "42"),
    Result::Err(_) => panic("a scalar must fit max_depth zero"),
  }
  match json::from_str_with::<i32>(" 7 ", zero_depth) {
    Result::Ok(value) => assert_eq!(value, 7),
    Result::Err(_) => panic("a decoded scalar must fit max_depth zero"),
  }
  let zero_text = Limits {
    max_depth: defaults.max_depth,
    max_collection: 0usize,
    max_string_bytes: 0usize,
    max_number_bytes: defaults.max_number_bytes,
  };
  match json::to_string_with("", zero_text) {
    Result::Ok(text) => assert_eq!(text.as_str(), "\"\""),
    Result::Err(_) => panic("an empty string must fit a zero string limit"),
  }
  let zero_empty_too_long = match json::to_string_with("a", zero_text) {
    Result::Ok(_) => panic("a non-empty string must exceed a zero limit"),
    Result::Err(error) => error,
  };
  assert(zero_empty_too_long.kind() == ErrorKind::LengthLimit);
}

@test
func json_strict_text_and_whitespace() {
  assert(decode::<i32>(" \t\r\n 42 \t\r\n ") == 42);
  let bom = expect_decode_error::<i32>("\u{FEFF}1");
  assert(bom.kind() == ErrorKind::Syntax);
  assert_eq!(bom.offset(), 0usize);
  let bom_after_space = expect_decode_error::<i32>(" \u{FEFF}1");
  assert(bom_after_space.kind() == ErrorKind::Syntax);
  assert_eq!(bom_after_space.offset(), 1usize);
  let bom_bytes: [u8; 4] = [0xefu8, 0xbbu8, 0xbfu8, 0x31u8];
  let bom_slice = match json::from_slice::<i32>(&bom_bytes) {
    Result::Ok(_) => panic("a BOM must be rejected"),
    Result::Err(error) => error,
  };
  assert(bom_slice.kind() == ErrorKind::Syntax);
  assert_eq!(bom_slice.offset(), 0usize);

  assert(expect_decode_error::<i32>("\u{000B}1").kind() == ErrorKind::Syntax);
  assert(expect_decode_error::<i32>("\u{000C}1").kind() == ErrorKind::Syntax);
  let nbsp = expect_decode_error::<i32>("\u{00A0}1");
  assert(nbsp.kind() == ErrorKind::Syntax);
  assert_eq!(nbsp.offset(), 0usize);
  let trailing_vtab = expect_decode_error::<i32>("1\u{000B}");
  assert(trailing_vtab.kind() == ErrorKind::Syntax);
  assert_eq!(trailing_vtab.offset(), 1usize);

  let comment = expect_decode_error::<i32>("// comment\n1");
  assert(comment.kind() == ErrorKind::Syntax);
  assert_eq!(comment.offset(), 0usize);
  let block_comment = expect_decode_error::<String>("/*x*/\"a\"");
  assert(block_comment.kind() == ErrorKind::Syntax);
  assert_eq!(block_comment.offset(), 0usize);
  let trailing_comment = expect_decode_error::<i32>("1 // comment");
  assert(trailing_comment.kind() == ErrorKind::TrailingData);
  assert_eq!(trailing_comment.offset(), 2usize);
}

@test
func json_slice_input_validates_utf8() {
  let valid: [u8; 5] = [32u8, 34u8, 65u8, 34u8, 32u8];
  match json::from_slice::<String>(&valid) {
    Result::Ok(text) => assert_eq!(text.as_str(), "A"),
    Result::Err(_) => panic("valid bytes must decode"),
  }

  let invalid: [u8; 3] = [34u8, 0xffu8, 34u8];
  let error = match json::from_slice::<String>(&invalid) {
    Result::Ok(_) => panic("invalid UTF-8 must fail"),
    Result::Err(error) => error,
  };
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
  expect_message(&error, "input is not valid UTF-8");
}

@test
func json_errors_report_lines_and_columns() {
  let mismatch = expect_decode_error::<i32>("\n  true");
  assert(mismatch.kind() == ErrorKind::TypeMismatch);
  assert_eq!(mismatch.offset(), 3usize);
  match mismatch.line() {
    Option::Some(value) => assert_eq!(value, 2usize),
    Option::None => panic("the error must carry a line"),
  }
  match mismatch.column() {
    Option::Some(value) => assert_eq!(value, 3usize),
    Option::None => panic("the error must carry a column"),
  }

  let escape = expect_decode_error::<String>("\n  \"a\\x\"");
  assert(escape.kind() == ErrorKind::Syntax);
  assert_eq!(escape.offset(), 6usize);
  match escape.line() {
    Option::Some(value) => assert_eq!(value, 2usize),
    Option::None => panic("the error must carry a line"),
  }
  match escape.column() {
    Option::Some(value) => assert_eq!(value, 6usize),
    Option::None => panic("the error must carry a column"),
  }

  let empty = expect_decode_error::<i32>("");
  assert(empty.kind() == ErrorKind::UnexpectedEnd);
  assert_eq!(empty.offset(), 0usize);
  match empty.line() {
    Option::Some(value) => assert_eq!(value, 1usize),
    Option::None => panic("the error must carry a line"),
  }
  match empty.column() {
    Option::Some(value) => assert_eq!(value, 1usize),
    Option::None => panic("the error must carry a column"),
  }
}

@test
func json_encoder_and_decoder_state_machine() {
  let mut encoder = json::Encoder::new();
  let first_value = 42i32;
  match encoder.encode(&first_value) {
    Result::Ok(()) => {}
    Result::Err(_) => panic("the first encode must succeed"),
  }
  match encoder.into_string() {
    Result::Ok(text) => assert_eq!(text.as_str(), "42"),
    Result::Err(_) => panic("into_string must return the encoded value"),
  }

  let mut reused = json::Encoder::new();
  let one = 1i32;
  let two = 2i32;
  match reused.encode(&one) {
    Result::Ok(()) => {}
    Result::Err(_) => panic("the first encode must succeed"),
  }
  match reused.encode(&two) {
    Result::Ok(()) => panic("a second encode must fail"),
    Result::Err(error) => assert(error.kind() == ErrorKind::InvalidState),
  }
  let _ = reused;

  let mut failed = json::Encoder::new();
  let bad = f64::from_bits(0x7ff0000000000000u64);
  match failed.encode(&bad) {
    Result::Ok(()) => panic("a non-finite float must fail"),
    Result::Err(error) => assert(error.kind() == ErrorKind::UnsupportedValue),
  }
  match failed.into_string() {
    Result::Ok(_) => panic("a failed encoder must not produce a string"),
    Result::Err(error) => assert(error.kind() == ErrorKind::InvalidState),
  }

  let empty_encoder = json::Encoder::new();
  match empty_encoder.into_string() {
    Result::Ok(_) => panic("an empty encoder must not produce a string"),
    Result::Err(error) => assert(error.kind() == ErrorKind::InvalidState),
  }

  let mut decoder = json::Decoder::new("42");
  let first: i32 = match decoder.decode::<i32>() {
    Result::Ok(value) => value,
    Result::Err(_) => panic("the first decode must succeed"),
  };
  assert_eq!(first, 42);
  let second: Result<i32, Error> = decoder.decode();
  match second {
    Result::Ok(_) => panic("a second decode must fail"),
    Result::Err(error) => assert(error.kind() == ErrorKind::InvalidState),
  }
  match decoder.finish() {
    Result::Ok(()) => {}
    Result::Err(error) => {
      let message = error_text(&error);
      panic(message.as_str())
    }
  }

  let mut trailing = json::Decoder::new("1 x");
  let value: i32 = match trailing.decode::<i32>() {
    Result::Ok(value) => value,
    Result::Err(_) => panic("the value before trailing data must decode"),
  };
  assert_eq!(value, 1);
  match trailing.finish() {
    Result::Ok(()) => panic("trailing data must fail"),
    Result::Err(error) => {
      assert(error.kind() == ErrorKind::TrailingData);
      assert_eq!(error.offset(), 2usize);
    }
  }

  let defaults = Limits::new();
  let limits = Limits {
    max_depth: defaults.max_depth,
    max_collection: defaults.max_collection,
    max_string_bytes: defaults.max_string_bytes,
    max_number_bytes: 3usize,
  };
  let mut limited = json::Decoder::with_limits("1234", limits);
  let limited_result: Result<i32, Error> = limited.decode();
  match limited_result {
    Result::Ok(_) => panic("a number over max_number_bytes must fail"),
    Result::Err(error) => assert(error.kind() == ErrorKind::LengthLimit),
  }
}
