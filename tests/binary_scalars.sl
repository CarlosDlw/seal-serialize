// Integration tests for canonical binary headers, scalar tags, varints,
// little-endian payloads, limits, malformed input, and trailing bytes.

use seal_serialize::Deserialize;
use seal_serialize::Error;
use seal_serialize::ErrorKind;
use seal_serialize::Limits;
use seal_serialize::Serialize;
use seal_serialize::binary;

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

func roundtrip_copy<T: Serialize + Deserialize + Copy>(value: T) -> T {
  let local = value;
  let bytes = encode(&local);
  decode::<T>(bytes.as_slice())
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

func limits_with_string(bytes: usize) -> Limits {
  let mut limits = Limits::new();
  limits.max_string_bytes = bytes;
  limits
}

func limits_with_depth(depth: usize) -> Limits {
  let mut limits = Limits::new();
  limits.max_depth = depth;
  limits
}

@test
func binary_header_and_scalar_layout_match_wire_contract() {
  let magic = binary::MAGIC;
  assert_bytes(&magic[0..4], [0x53u8, 0x4Cu8, 0x53u8, 0x42u8]);
  assert_eq!(binary::FORMAT_VERSION, 1u8);

  assert_encoded((), [0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x00u8]);

  assert_encoded(true, [0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x01u8, 0x01u8]);
  assert_encoded(false, [0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x01u8, 0x00u8]);

  assert_encoded((-1i8), [0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x10u8, 0xFFu8]);
  assert_encoded((-2i16), [0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x11u8, 0xFEu8, 0xFFu8]);
  assert_encoded(
    0x01020304i32,
    [0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x12u8, 0x04u8, 0x03u8, 0x02u8, 0x01u8],
  );
  assert_encoded(
    0x0102030405060708i64,
    [
      0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x13u8,
      0x08u8, 0x07u8, 0x06u8, 0x05u8, 0x04u8, 0x03u8, 0x02u8, 0x01u8,
    ],
  );
  assert_encoded(
    1i128,
    [
      0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x14u8,
      0x01u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8,
      0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8,
    ],
  );
  assert_encoded(
    1isize,
    [
      0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x15u8,
      0x01u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8,
    ],
  );

  assert_encoded(0xFFu8, [0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x18u8, 0xFFu8]);
  assert_encoded(0x1234u16, [0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x19u8, 0x34u8, 0x12u8]);
  assert_encoded(
    0x01020304u32,
    [0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x1Au8, 0x04u8, 0x03u8, 0x02u8, 0x01u8],
  );
  assert_encoded(
    0x0102030405060708u64,
    [
      0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x1Bu8,
      0x08u8, 0x07u8, 0x06u8, 0x05u8, 0x04u8, 0x03u8, 0x02u8, 0x01u8,
    ],
  );
  assert_encoded(
    2u128,
    [
      0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x1Cu8,
      0x02u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8,
      0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8,
    ],
  );
  assert_encoded(
    2usize,
    [
      0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x1Du8,
      0x02u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8,
    ],
  );

  assert_encoded(
    1.0f32,
    [0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x20u8, 0x00u8, 0x00u8, 0x80u8, 0x3Fu8],
  );
  assert_encoded(
    1.0f64,
    [
      0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x21u8,
      0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8, 0xF0u8, 0x3Fu8,
    ],
  );

  assert_encoded(
    'A',
    [0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x22u8, 0x41u8, 0x00u8, 0x00u8, 0x00u8],
  );
  assert_encoded(
    '\u{1F600}',
    [0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x22u8, 0x00u8, 0xF6u8, 0x01u8, 0x00u8],
  );

  let text = "hi";
  let text_bytes = encode(&text);
  assert_bytes(
    text_bytes.as_slice(),
    [0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x23u8, 0x02u8, 0x68u8, 0x69u8],
  );
  let empty = "";
  let empty_bytes = encode(&empty);
  assert_bytes(
    empty_bytes.as_slice(),
    [0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x23u8, 0x00u8],
  );
  let accented = "é";
  let accented_bytes = encode(&accented);
  assert_bytes(
    accented_bytes.as_slice(),
    [0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x23u8, 0x02u8, 0xC3u8, 0xA9u8],
  );

  let none: Option<i32> = Option::None;
  let none_bytes = encode(&none);
  assert_bytes(
    none_bytes.as_slice(),
    [0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x02u8],
  );
  let some: Option<i32> = Option::Some(1);
  let some_bytes = encode(&some);
  assert_bytes(
    some_bytes.as_slice(),
    [
      0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x03u8,
      0x12u8, 0x01u8, 0x00u8, 0x00u8, 0x00u8,
    ],
  );
}

@test
func binary_scalars_roundtrip_at_boundaries() {
  let unit_bytes = [0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x00u8];
  let unit_value: () = decode(&unit_bytes);
  let _ = unit_value;

  assert(roundtrip_copy(true));
  assert(!roundtrip_copy(false));

  assert(roundtrip_copy(i8::MIN) == i8::MIN);
  assert(roundtrip_copy(i8::MAX) == i8::MAX);
  assert(roundtrip_copy(i16::MIN) == i16::MIN);
  assert(roundtrip_copy(i16::MAX) == i16::MAX);
  assert(roundtrip_copy(i32::MIN) == i32::MIN);
  assert(roundtrip_copy(i32::MAX) == i32::MAX);
  assert(roundtrip_copy(i64::MIN) == i64::MIN);
  assert(roundtrip_copy(i64::MAX) == i64::MAX);
  assert(roundtrip_copy(i128::MIN) == i128::MIN);
  assert(roundtrip_copy(i128::MAX) == i128::MAX);
  assert(roundtrip_copy(isize::MIN) == isize::MIN);
  assert(roundtrip_copy(isize::MAX) == isize::MAX);

  assert(roundtrip_copy(u8::MIN) == u8::MIN);
  assert(roundtrip_copy(u8::MAX) == u8::MAX);
  assert(roundtrip_copy(u16::MIN) == u16::MIN);
  assert(roundtrip_copy(u16::MAX) == u16::MAX);
  assert(roundtrip_copy(u32::MIN) == u32::MIN);
  assert(roundtrip_copy(u32::MAX) == u32::MAX);
  assert(roundtrip_copy(u64::MIN) == u64::MIN);
  assert(roundtrip_copy(u64::MAX) == u64::MAX);
  assert(roundtrip_copy(u128::MIN) == u128::MIN);
  assert(roundtrip_copy(u128::MAX) == u128::MAX);
  assert(roundtrip_copy(usize::MIN) == usize::MIN);
  assert(roundtrip_copy(usize::MAX) == usize::MAX);

  assert(roundtrip_copy('\u{0}') == '\u{0}');
  assert(roundtrip_copy('A') == 'A');
  assert(roundtrip_copy('é') == 'é');
  assert(roundtrip_copy('€') == '€');
  assert(roundtrip_copy('😀') == '😀');
  assert(roundtrip_copy('\u{10FFFF}') == '\u{10FFFF}');

  let joined = "aé€😀";
  let joined_bytes = encode(&joined);
  let joined_back: String = decode(joined_bytes.as_slice());
  assert_eq!(joined_back.as_str(), joined);

  let nested: Option<Option<u8>> = Option::Some(Option::None);
  let nested_bytes = encode(&nested);
  assert_bytes(
    nested_bytes.as_slice(),
    [0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x03u8, 0x02u8],
  );
  let nested_back: Option<Option<u8>> = decode(nested_bytes.as_slice());
  match nested_back {
    Option::Some(inner) => match inner {
      Option::None => {}
      Option::Some(_) => panic("expected nested None"),
    },
    Option::None => panic("expected outer Some"),
  }
}

@test
func binary_floats_preserve_exact_bits() {
  let f32_values: [f32; 8] = [
    0.0,
    -0.0,
    1.5,
    f32::from_bits(1u32),
    f32::MAX,
    f32::MIN,
    f32::from_bits(0x7f800000u32),
    f32::from_bits(0xff800000u32),
  ];
  let mut index: usize = 0;
  while index < f32_values.len() {
    let value = f32_values[index];
    let back = roundtrip_copy(value);
    assert_eq!(back.to_bits(), value.to_bits());
    index += 1usize;
  }

  let f64_values: [f64; 8] = [
    0.0,
    -0.0,
    1.5,
    f64::from_bits(1u64),
    f64::MAX,
    f64::MIN,
    f64::from_bits(0x7ff0000000000000u64),
    f64::from_bits(0xfff0000000000000u64),
  ];
  index = 0;
  while index < f64_values.len() {
    let value = f64_values[index];
    let back = roundtrip_copy(value);
    assert_eq!(back.to_bits(), value.to_bits());
    index += 1usize;
  }

  let nan32 = f32::from_bits(0x7fc00042u32);
  assert_encoded(
    nan32,
    [0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x20u8, 0x42u8, 0x00u8, 0xC0u8, 0x7Fu8],
  );
  let nan32_back = roundtrip_copy(nan32);
  assert_eq!(nan32_back.to_bits(), 0x7fc00042u32);

  let nan64 = f64::from_bits(0x7ff8000000000042u64);
  assert_encoded(
    nan64,
    [
      0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x21u8,
      0x42u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8, 0xF8u8, 0x7Fu8,
    ],
  );
  let nan64_back = roundtrip_copy(nan64);
  assert_eq!(nan64_back.to_bits(), 0x7ff8000000000042u64);
}

@test
func binary_varints_use_canonical_shortest_form() {
  let mut text = String::new();
  let mut index: usize = 0;
  while index < 127 {
    text.push('a');
    index += 1usize;
  }
  let bytes127 = encode(&text);
  assert_eq!(bytes127[5usize], 0x23u8);
  assert_eq!(bytes127[6usize], 0x7Fu8);
  let text127: String = decode(bytes127.as_slice());
  assert_eq!(text127.len(), 127usize);
  assert_eq!(text127.as_str(), text.as_str());

  text.push('a');
  let bytes128 = encode(&text);
  assert_eq!(bytes128[6usize], 0x80u8);
  assert_eq!(bytes128[7usize], 0x01u8);
  let text128: String = decode(bytes128.as_slice());
  assert_eq!(text128.len(), 128usize);
  assert_eq!(text128.as_str(), text.as_str());
}

@test
func binary_header_rejects_bad_magic_version_and_truncation() {
  let empty: [u8; 0] = [];
  let error_empty = expect_decode_error::<u8>(&empty[0..0]);
  assert(error_empty.kind() == ErrorKind::UnexpectedEnd);
  assert_eq!(error_empty.offset(), 0usize);

  let short_magic = [0x53u8, 0x4Cu8, 0x53u8];
  let error_short_magic = expect_decode_error::<u8>(&short_magic);
  assert(error_short_magic.kind() == ErrorKind::UnexpectedEnd);
  assert_eq!(error_short_magic.offset(), 3usize);

  let bad_magic = [0x00u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x00u8];
  let error_bad_magic = expect_decode_error::<()>(&bad_magic);
  assert(error_bad_magic.kind() == ErrorKind::InvalidMagic);
  assert_eq!(error_bad_magic.offset(), 0usize);

  let bad_last_magic = [0x53u8, 0x4Cu8, 0x53u8, 0x00u8, 0x01u8, 0x00u8];
  let error_bad_last = expect_decode_error::<()>(&bad_last_magic);
  assert(error_bad_last.kind() == ErrorKind::InvalidMagic);
  assert_eq!(error_bad_last.offset(), 3usize);

  let truncated_version = [0x53u8, 0x4Cu8, 0x53u8, 0x42u8];
  let error_version_missing = expect_decode_error::<()>(&truncated_version);
  assert(error_version_missing.kind() == ErrorKind::UnexpectedEnd);
  assert_eq!(error_version_missing.offset(), 4usize);

  let bad_version = [0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x02u8, 0x00u8];
  let error_version = expect_decode_error::<()>(&bad_version);
  assert(error_version.kind() == ErrorKind::UnsupportedVersion);
  assert_eq!(error_version.offset(), 4usize);

  let no_value = [0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8];
  let error_no_value = expect_decode_error::<u8>(&no_value);
  assert(error_no_value.kind() == ErrorKind::UnexpectedEnd);
  assert_eq!(error_no_value.offset(), 5usize);
}

@test
func binary_rejects_trailing_bytes_after_a_value() {
  let trailing_unit = [0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x00u8, 0x00u8];
  let unit_error = expect_decode_error::<()>(&trailing_unit);
  assert(unit_error.kind() == ErrorKind::TrailingData);
  assert_eq!(unit_error.offset(), 6usize);

  let trailing_scalar = [
    0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x18u8, 0x07u8, 0x01u8,
  ];
  let scalar_error = expect_decode_error::<u8>(&trailing_scalar);
  assert(scalar_error.kind() == ErrorKind::TrailingData);
  assert_eq!(scalar_error.offset(), 7usize);
}

@test
func binary_rejects_unassigned_tags_and_type_mismatches() {
  let unassigned = [
    0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x04u8,
  ];
  let invalid_tag = expect_decode_error::<i32>(&unassigned);
  assert(invalid_tag.kind() == ErrorKind::InvalidTag);
  assert_eq!(invalid_tag.offset(), 5usize);

  let gap_tag = [
    0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x16u8,
  ];
  let invalid_gap = expect_decode_error::<()>(&gap_tag);
  assert(invalid_gap.kind() == ErrorKind::InvalidTag);

  let high_tag = [
    0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x28u8,
  ];
  let invalid_high = expect_decode_error::<u8>(&high_tag);
  assert(invalid_high.kind() == ErrorKind::InvalidTag);

  let unit_bytes = [0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x00u8];
  let mismatch = expect_decode_error::<u8>(&unit_bytes);
  assert(mismatch.kind() == ErrorKind::TypeMismatch);
  assert_eq!(mismatch.offset(), 5usize);

  let u32_bytes = [
    0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x1Au8, 0x01u8, 0x00u8, 0x00u8, 0x00u8,
  ];
  let mismatch_width = expect_decode_error::<i32>(&u32_bytes);
  assert(mismatch_width.kind() == ErrorKind::TypeMismatch);

  let bool_bytes = [
    0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x01u8, 0x01u8,
  ];
  let mismatch_bool = expect_decode_error::<Option<u8>>(&bool_bytes);
  assert(mismatch_bool.kind() == ErrorKind::TypeMismatch);

  let option_bad_tag = [
    0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x04u8,
  ];
  let option_tag_error = expect_decode_error::<Option<u8>>(&option_bad_tag);
  assert(option_tag_error.kind() == ErrorKind::InvalidTag);
}

@test
func binary_rejects_invalid_scalar_payloads() {
  let bad_bool = [
    0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x01u8, 0x02u8,
  ];
  let bool_error = expect_decode_error::<bool>(&bad_bool);
  assert(bool_error.kind() == ErrorKind::InvalidBool);
  assert_eq!(bool_error.offset(), 6usize);

  let surrogate = [
    0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x22u8, 0x00u8, 0xD8u8, 0x00u8, 0x00u8,
  ];
  let surrogate_error = expect_decode_error::<char>(&surrogate);
  assert(surrogate_error.kind() == ErrorKind::InvalidChar);
  assert_eq!(surrogate_error.offset(), 6usize);

  let too_large = [
    0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x22u8, 0x00u8, 0x00u8, 0x11u8, 0x00u8,
  ];
  let large_error = expect_decode_error::<char>(&too_large);
  assert(large_error.kind() == ErrorKind::InvalidChar);

  let bad_utf8 = [
    0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x23u8, 0x01u8, 0xFFu8,
  ];
  let utf8_error = expect_decode_error::<String>(&bad_utf8);
  assert(utf8_error.kind() == ErrorKind::InvalidUtf8);
  assert_eq!(utf8_error.offset(), 7usize);

  let bad_utf8_after_prefix = [
    0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x23u8, 0x02u8, 0x61u8, 0xFFu8,
  ];
  let prefix_error = expect_decode_error::<String>(&bad_utf8_after_prefix);
  assert(prefix_error.kind() == ErrorKind::InvalidUtf8);
  assert_eq!(prefix_error.offset(), 8usize);

  let overlong_utf8 = [
    0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x23u8, 0x02u8, 0xC0u8, 0x80u8,
  ];
  let overlong_error = expect_decode_error::<String>(&overlong_utf8);
  assert(overlong_error.kind() == ErrorKind::InvalidUtf8);
  assert_eq!(overlong_error.offset(), 7usize);

  let truncated_string = [
    0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x23u8, 0x03u8, 0x61u8, 0x62u8,
  ];
  let truncated_error = expect_decode_error::<String>(&truncated_string);
  assert(truncated_error.kind() == ErrorKind::UnexpectedEnd);
  assert_eq!(truncated_error.offset(), 9usize);
}

@test
func binary_rejects_noncanonical_and_bad_varints() {
  let overlong = [
    0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x23u8, 0x80u8, 0x00u8,
  ];
  let overlong_error = expect_decode_error::<String>(&overlong);
  assert(overlong_error.kind() == ErrorKind::InvalidVarint);

  let non_shortest = [
    0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x23u8, 0x81u8, 0x00u8,
  ];
  let shortest_error = expect_decode_error::<String>(&non_shortest);
  assert(shortest_error.kind() == ErrorKind::InvalidVarint);

  let truncated_varint = [
    0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x23u8, 0x80u8,
  ];
  let truncated_error = expect_decode_error::<String>(&truncated_varint);
  assert(truncated_error.kind() == ErrorKind::InvalidVarint);
  assert_eq!(truncated_error.offset(), 7usize);

  let overflow = [
    0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x23u8,
    0x80u8, 0x80u8, 0x80u8, 0x80u8, 0x80u8, 0x80u8, 0x80u8, 0x80u8, 0x80u8,
    0x02u8,
  ];
  let overflow_error = expect_decode_error::<String>(&overflow);
  assert(overflow_error.kind() == ErrorKind::InvalidVarint);

  let last_zero = [
    0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x23u8,
    0x80u8, 0x80u8, 0x80u8, 0x80u8, 0x80u8, 0x80u8, 0x80u8, 0x80u8, 0x80u8,
    0x00u8,
  ];
  let last_zero_error = expect_decode_error::<String>(&last_zero);
  assert(last_zero_error.kind() == ErrorKind::InvalidVarint);
}

@test
func binary_rejects_truncated_scalar_payloads() {
  let missing_bool = [
    0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x01u8,
  ];
  let bool_error = expect_decode_error::<bool>(&missing_bool);
  assert(bool_error.kind() == ErrorKind::UnexpectedEnd);
  assert_eq!(bool_error.offset(), 6usize);

  let missing_i32 = [
    0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x12u8, 0x01u8, 0x02u8, 0x03u8,
  ];
  let i32_error = expect_decode_error::<i32>(&missing_i32);
  assert(i32_error.kind() == ErrorKind::UnexpectedEnd);
  assert_eq!(i32_error.offset(), 9usize);

  let missing_i128 = [
    0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x14u8,
    0x01u8, 0x02u8, 0x03u8, 0x04u8, 0x05u8, 0x06u8, 0x07u8, 0x08u8,
    0x09u8, 0x0Au8, 0x0Bu8, 0x0Cu8, 0x0Du8, 0x0Eu8, 0x0Fu8,
  ];
  let i128_error = expect_decode_error::<i128>(&missing_i128);
  assert(i128_error.kind() == ErrorKind::UnexpectedEnd);
  assert_eq!(i128_error.offset(), 21usize);

  let missing_f64 = [
    0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x21u8,
    0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8, 0x00u8,
  ];
  let f64_error = expect_decode_error::<f64>(&missing_f64);
  assert(f64_error.kind() == ErrorKind::UnexpectedEnd);
  assert_eq!(f64_error.offset(), 13usize);

  let missing_char = [
    0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x22u8, 0x41u8, 0x00u8, 0x00u8,
  ];
  let char_error = expect_decode_error::<char>(&missing_char);
  assert(char_error.kind() == ErrorKind::UnexpectedEnd);
  assert_eq!(char_error.offset(), 9usize);

  let missing_option_payload = [
    0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x03u8,
  ];
  let option_error = expect_decode_error::<Option<u8>>(&missing_option_payload);
  assert(option_error.kind() == ErrorKind::UnexpectedEnd);
  assert_eq!(option_error.offset(), 6usize);
}

@test
func binary_enforces_string_and_depth_limits() {
  let scalar_limits = limits_with_depth(0);
  let mut scalar_encoder = binary::Encoder::with_limits(scalar_limits);
  let scalar_value = 9u16;
  match scalar_encoder.encode(&scalar_value) {
    Result::Ok(()) => {}
    Result::Err(_) => panic("a root scalar must fit max_depth zero"),
  }
  let scalar_bytes = match scalar_encoder.into_bytes() {
    Result::Ok(bytes) => bytes,
    Result::Err(_) => panic("a root scalar must fit max_depth zero"),
  };
  let scalar_back: u16 = match binary::from_bytes_with::<u16>(scalar_bytes.as_slice(), scalar_limits) {
    Result::Ok(value) => value,
    Result::Err(_) => panic("a root scalar must fit max_depth zero"),
  };
  assert_eq!(scalar_back, 9u16);

  let text = "abc";
  let encode_error = expect_encode_error_with(&text, limits_with_string(2));
  assert(encode_error.kind() == ErrorKind::LengthLimit);
  assert_eq!(encode_error.offset(), 5usize);

  let encoded_text = encode(&text);
  let decode_error = expect_decode_error_with::<String>(encoded_text.as_slice(), limits_with_string(2));
  assert(decode_error.kind() == ErrorKind::LengthLimit);
  assert_eq!(decode_error.offset(), 6usize);

  let empty = "";
  let empty_limits = limits_with_string(0);
  match binary::to_bytes_with(&empty, empty_limits) {
    Result::Ok(bytes) => {
      let decoded: String = match binary::from_bytes_with::<String>(bytes.as_slice(), empty_limits) {
        Result::Ok(value) => value,
        Result::Err(_) => panic("an empty string must fit max_string_bytes zero"),
      };
      assert_eq!(decoded.len(), 0usize);
    }
    Result::Err(_) => panic("an empty string must fit max_string_bytes zero"),
  }
}

@test
func binary_enforces_option_depth_limits() {
  let none: Option<u8> = Option::None;
  let encode_none_error = expect_encode_error_with(&none, limits_with_depth(0));
  assert(encode_none_error.kind() == ErrorKind::DepthLimit);

  let none_encoded = encode(&none);
  let decode_none_error = expect_decode_error_with::<Option<u8>>(none_encoded.as_slice(), limits_with_depth(0));
  assert(decode_none_error.kind() == ErrorKind::DepthLimit);

  let some: Option<u8> = Option::Some(7);
  let some_encoded = encode(&some);
  let some_limits = limits_with_depth(1);
  match binary::to_bytes_with(&some, some_limits) {
    Result::Ok(bytes) => {
      let decoded: Option<u8> = match binary::from_bytes_with::<Option<u8>>(bytes.as_slice(), some_limits) {
        Result::Ok(value) => value,
        Result::Err(_) => panic("Some with one level must fit max_depth one"),
      };
      match decoded {
        Option::Some(value) => assert_eq!(value, 7u8),
        Option::None => panic("expected Some"),
      }
    }
    Result::Err(_) => panic("Some with one level must fit max_depth one"),
  }
  let encode_zero_error = expect_encode_error_with(&some, limits_with_depth(0));
  assert(encode_zero_error.kind() == ErrorKind::DepthLimit);
  let decode_zero_error = expect_decode_error_with::<Option<u8>>(some_encoded.as_slice(), limits_with_depth(0));
  assert(decode_zero_error.kind() == ErrorKind::DepthLimit);

  let nested: Option<Option<u8>> = Option::Some(Option::Some(1));
  let encode_nested_error = expect_encode_error_with(&nested, limits_with_depth(1));
  assert(encode_nested_error.kind() == ErrorKind::DepthLimit);
  let nested_encoded = encode(&nested);
  let decode_nested_error = expect_decode_error_with::<Option<Option<u8>>>(nested_encoded.as_slice(), limits_with_depth(1));
  assert(decode_nested_error.kind() == ErrorKind::DepthLimit);
}

@test
func binary_encoder_and_decoder_state_is_enforced() {
  let first = 1i32;
  let second = 2i32;
  let mut encoder = binary::Encoder::new();
  match encoder.encode(&first) {
    Result::Ok(()) => {}
    Result::Err(_) => panic("first encode must succeed"),
  }
  match encoder.encode(&second) {
    Result::Err(error) => assert(error.kind() == ErrorKind::InvalidState),
    Result::Ok(()) => panic("reused encoder must fail"),
  }
  let bytes = match encoder.into_bytes() {
    Result::Ok(bytes) => bytes,
    Result::Err(_) => panic("completed encoder must return bytes"),
  };
  assert_eq!(bytes.len(), 10usize);

  let input = [0x53u8, 0x4Cu8, 0x53u8, 0x42u8, 0x01u8, 0x18u8, 0x05u8];
  let mut decoder = binary::Decoder::new(&input);
  let value: u8 = match decoder.decode::<u8>() {
    Result::Ok(value) => value,
    Result::Err(_) => panic("decoder must read the scalar"),
  };
  assert_eq!(value, 5u8);
  match decoder.finish() {
    Result::Ok(()) => {}
    Result::Err(_) => panic("finish must accept the consumed input"),
  }
  match decoder.decode::<u8>() {
    Result::Err(error) => assert(error.kind() == ErrorKind::InvalidState),
    Result::Ok(_) => panic("a finished decoder must reject another value"),
  }
}
