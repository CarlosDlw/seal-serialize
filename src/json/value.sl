//! Dynamic JSON value model.
//!
//! `Value` represents any strict JSON value with deterministic object output
//! through `BTreeMap<String, Value>`. Numbers keep the category selected by the
//! parser: signed 64-bit integers, unsigned 64-bit integers above `i64::MAX`,
//! and finite 64-bit floats for fraction or exponent tokens. Object keys are
//! unique and sorted. Equality compares categories and values; floats use
//! standard numeric equality, so `PartialEq` is implemented but not `Eq`.
//!
//! `Value` implements the shared `Serialize` and `Deserialize` traits. JSON
//! text parsing uses the same strict grammar, limits, duplicate-key checks, and
//! path-aware errors as typed decoding. Binary encoding preserves the value
//! model shape through the canonical value-model tags (`unit`, `bool`, `i64`,
//! `u64`, `f64`, `string`, `sequence`, and `map`).

module json;

use de::Decoder;
use de::Deserialize;
use de::ValueVisitor;
use error::Error;
use error::ErrorKind;
use ser::Serialize;
use ser::Serializer;
use std::btreemap::BTreeMap;
use std::option::Option;
use std::result::Result;
use std::string::String;
use std::vec::Vec;

/// A JSON number classified by its parsed representation.
public enum Number {
  /// Signed 64-bit integer from integer syntax in `[-2^63, 2^63 - 1]`.
  Integer(i64),
  /// Unsigned 64-bit integer from integer syntax above `i64::MAX`.
  Unsigned(u64),
  /// Finite 64-bit float from fraction or exponent syntax, including `-0.0`.
  Float(f64),
}

impl Copy for Number {}

impl Clone for Number {
  func clone(self: *Number) -> Number {
    *self
  }
}

/// Compares two numbers by category and payload value.
func number_equal(first: *Number, second: *Number) -> bool {
  match first {
    Number::Integer(left) => match second {
      Number::Integer(right) => left == right,
      _ => false,
    },
    Number::Unsigned(left) => match second {
      Number::Unsigned(right) => left == right,
      _ => false,
    },
    Number::Float(left) => match second {
      Number::Float(right) => left == right,
      _ => false,
    },
  }
}

impl PartialEq for Number {
  func eq(self: *Number, other: *Number) -> bool {
    number_equal(self, other)
  }
}

impl Number {
  /// Reports whether this number is a signed integer.
  public func is_integer(self: *Number) -> bool {
    match self {
      Number::Integer(_) => true,
      _ => false,
    }
  }

  /// Reports whether this number is an unsigned integer.
  public func is_unsigned(self: *Number) -> bool {
    match self {
      Number::Unsigned(_) => true,
      _ => false,
    }
  }

  /// Reports whether this number is a 64-bit float.
  public func is_float(self: *Number) -> bool {
    match self {
      Number::Float(_) => true,
      _ => false,
    }
  }

  /// Returns the signed 64-bit value when it is exactly representable.
  ///
  /// `Integer` always succeeds; `Unsigned` succeeds when it is at most
  /// `i64::MAX`; `Float` returns `None` even when the float is integral.
  public func as_i64(self: *Number) -> Option<i64> {
    match self {
      Number::Integer(value) => Option::Some(value),
      Number::Unsigned(value) => {
        if value <= (i64::MAX as u64) {
          Option::Some(value as i64)
        } else {
          Option::None
        }
      }
      Number::Float(_) => Option::None,
    }
  }

  /// Returns the unsigned 64-bit value when it is exactly representable.
  ///
  /// `Unsigned` always succeeds; non-negative `Integer` succeeds; `Float`
  /// returns `None`.
  public func as_u64(self: *Number) -> Option<u64> {
    match self {
      Number::Integer(value) => {
        if value >= 0i64 {
          Option::Some(value as u64)
        } else {
          Option::None
        }
      }
      Number::Unsigned(value) => Option::Some(value),
      Number::Float(_) => Option::None,
    }
  }

  /// Returns the numeric value as a 64-bit float.
  ///
  /// Integer conversions can round values above 2^53. Float values, including
  /// signed zero and bit patterns, are returned unchanged.
  public func as_f64(self: *Number) -> Option<f64> {
    match self {
      Number::Integer(value) => Option::Some(value as f64),
      Number::Unsigned(value) => Option::Some(value as f64),
      Number::Float(value) => Option::Some(value),
    }
  }
}

/// Any strict JSON value.
///
/// `Object` stores entries in a `BTreeMap`, so iteration and encoded output are
/// sorted by key. Duplicate keys are rejected while parsing.
public enum Value {
  /// JSON `null`.
  Null,
  /// JSON `true` or `false`.
  Bool(bool),
  /// A categorized JSON number.
  Number(Number),
  /// A UTF-8 string.
  String(String),
  /// A JSON array.
  Array(Vec<Value>),
  /// A JSON object with unique keys stored in ascending order.
  Object(BTreeMap<String, Value>),
}

/// Compares two values structurally.
func value_equal(first: *Value, second: *Value) -> bool {
  match first {
    Value::Null => match second {
      Value::Null => true,
      _ => false,
    },
    Value::Bool(left) => match second {
      Value::Bool(right) => left == right,
      _ => false,
    },
    Value::Number(left) => match second {
      Value::Number(right) => number_equal(&left, &right),
      _ => false,
    },
    Value::String(left) => match second {
      Value::String(right) => (*left).as_str() == (*right).as_str(),
      _ => false,
    },
    Value::Array(left) => match second {
      Value::Array(right) => {
        if (*left).len() != (*right).len() {
          false
        } else {
          let mut equal = true;
          let mut index = 0usize;
          while index < (*left).len() {
            if !value_equal(&(*left)[index], &(*right)[index]) {
              equal = false;
              break;
            }
            index += 1usize;
          }
          equal
        }
      }
      _ => false,
    },
    Value::Object(left) => match second {
      Value::Object(right) => {
        if (*left).len() != (*right).len() {
          false
        } else {
          let mut equal = true;
          let mut left_cursor = (*left).iter();
          let mut right_cursor = (*right).iter();
          while left_cursor.has_next() && right_cursor.has_next() {
            let left_pair = left_cursor.next();
            let right_pair = right_cursor.next();
            if (*left_pair.0).as_str() != (*right_pair.0).as_str()
              || !value_equal(left_pair.1, right_pair.1) {
              equal = false;
              break;
            }
          }
          equal
        }
      }
      _ => false,
    },
  }
}

impl PartialEq for Value {
  func eq(self: *Value, other: *Value) -> bool {
    value_equal(self, other)
  }
}

impl Value {
  /// Reports whether this value is `null`.
  public func is_null(self: *Value) -> bool {
    match self {
      Value::Null => true,
      _ => false,
    }
  }

  /// Reports whether this value is a boolean.
  public func is_bool(self: *Value) -> bool {
    match self {
      Value::Bool(_) => true,
      _ => false,
    }
  }

  /// Reports whether this value is a number.
  public func is_number(self: *Value) -> bool {
    match self {
      Value::Number(_) => true,
      _ => false,
    }
  }

  /// Reports whether this value is a string.
  public func is_string(self: *Value) -> bool {
    match self {
      Value::String(_) => true,
      _ => false,
    }
  }

  /// Reports whether this value is an array.
  public func is_array(self: *Value) -> bool {
    match self {
      Value::Array(_) => true,
      _ => false,
    }
  }

  /// Reports whether this value is an object.
  public func is_object(self: *Value) -> bool {
    match self {
      Value::Object(_) => true,
      _ => false,
    }
  }

  /// Returns the boolean payload when this value is a boolean.
  public func as_bool(self: *Value) -> Option<bool> {
    match self {
      Value::Bool(value) => Option::Some(value),
      _ => Option::None,
    }
  }

  /// Returns the number payload when this value is a number.
  public func as_number(self: *Value) -> Option<Number> {
    match self {
      Value::Number(value) => Option::Some(value),
      _ => Option::None,
    }
  }

  /// Returns the signed 64-bit value when this value is an exactly
  /// representable integer.
  public func as_i64(self: *Value) -> Option<i64> {
    match self {
      Value::Number(value) => value.as_i64(),
      _ => Option::None,
    }
  }

  /// Returns the unsigned 64-bit value when this value is an exactly
  /// representable unsigned integer.
  public func as_u64(self: *Value) -> Option<u64> {
    match self {
      Value::Number(value) => value.as_u64(),
      _ => Option::None,
    }
  }

  /// Returns the numeric value as a 64-bit float when this value is a number.
  public func as_f64(self: *Value) -> Option<f64> {
    match self {
      Value::Number(value) => value.as_f64(),
      _ => Option::None,
    }
  }

  /// Returns the string content when this value is a string.
  public func as_str(self: *Value) -> Option<*str> {
    match self {
      Value::String(text) => Option::Some((*text).as_str()),
      _ => Option::None,
    }
  }

  /// Returns the string storage when this value is a string.
  public func as_string(self: *Value) -> Option<*String> {
    match self {
      Value::String(text) => Option::Some(text),
      _ => Option::None,
    }
  }

  /// Returns the array storage when this value is an array.
  public func as_array(self: *Value) -> Option<*Vec<Value>> {
    match self {
      Value::Array(values) => Option::Some(values),
      _ => Option::None,
    }
  }

  /// Returns the mutable array storage when this value is an array.
  public func as_array_mut(self: *mut Value) -> Option<*mut Vec<Value>> {
    match self {
      Value::Array(values) => Option::Some(values),
      _ => Option::None,
    }
  }

  /// Returns the object storage when this value is an object.
  public func as_object(self: *Value) -> Option<*BTreeMap<String, Value>> {
    match self {
      Value::Object(object) => Option::Some(object),
      _ => Option::None,
    }
  }

  /// Returns the mutable object storage when this value is an object.
  public func as_object_mut(self: *mut Value) -> Option<*mut BTreeMap<String, Value>> {
    match self {
      Value::Object(object) => Option::Some(object),
      _ => Option::None,
    }
  }

  /// Returns the object member stored under `key`.
  public func get(self: *Value, key: *str) -> Option<*Value> {
    match self {
      Value::Object(object) => {
        let mut cursor = (*object).iter();
        while cursor.has_next() {
          let pair = cursor.next();
          if (*pair.0).as_str() == key {
            return Option::Some(pair.1);
          }
        }
        Option::None
      }
      _ => Option::None,
    }
  }

  /// Returns the array element at `index`, if present.
  public func get_index(self: *Value, index: usize) -> Option<*Value> {
    match self {
      Value::Array(values) => {
        if index < (*values).len() {
          Option::Some(&(*values)[index])
        } else {
          Option::None
        }
      }
      _ => Option::None,
    }
  }
}

impl Serialize for Value {
  func serialize<S: Serializer>(
    self: *Value,
    serializer: *mut S,
  ) -> Result<(), Error> {
    match self {
      Value::Null => serializer.serialize_unit(),
      Value::Bool(value) => serializer.serialize_bool(value),
      Value::Number(number) => match number {
        Number::Integer(value) => serializer.serialize_i64(value),
        Number::Unsigned(value) => serializer.serialize_u64(value),
        Number::Float(value) => serializer.serialize_f64(value),
      },
      Value::String(text) => serializer.serialize_str((*text).as_str()),
      Value::Array(values) => {
        serializer.serialize_seq(Option::Some((*values).len()))?;
        let mut cursor = (*values).iter();
        while cursor.has_next() {
          let item = cursor.next();
          <Value as Serialize>::serialize(item, serializer)?;
        }
        serializer.serialize_seq_end()
      }
      Value::Object(object) => {
        serializer.serialize_map(Option::Some((*object).len()))?;
        let mut cursor = (*object).iter();
        while cursor.has_next() {
          let pair = cursor.next();
          serializer.serialize_str((*pair.0).as_str())?;
          <Value as Serialize>::serialize(pair.1, serializer)?;
        }
        serializer.serialize_map_end()
      }
    }
  }
}

/// Holds the value produced by one `ValueVisitor` pass.
struct ValueBuilder {
  value: Value,
}

impl ValueBuilder {
  /// Creates a builder with a placeholder that every visitor method replaces.
  func new() -> ValueBuilder {
    ValueBuilder { value: Value::Null }
  }

  /// Consumes the builder and returns the visited value.
  func into_value(self: ValueBuilder) -> Value {
    self.value
  }
}

impl ValueVisitor for ValueBuilder {
  func visit_null(self: *mut ValueBuilder) -> Result<(), Error> {
    (*self).value = Value::Null;
    Result::Ok(())
  }

  func visit_bool(self: *mut ValueBuilder, value: bool) -> Result<(), Error> {
    (*self).value = Value::Bool(value);
    Result::Ok(())
  }

  func visit_i64(self: *mut ValueBuilder, value: i64) -> Result<(), Error> {
    (*self).value = Value::Number(Number::Integer(value));
    Result::Ok(())
  }

  func visit_u64(self: *mut ValueBuilder, value: u64) -> Result<(), Error> {
    (*self).value = Value::Number(Number::Unsigned(value));
    Result::Ok(())
  }

  func visit_f64(self: *mut ValueBuilder, value: f64) -> Result<(), Error> {
    (*self).value = Value::Number(Number::Float(value));
    Result::Ok(())
  }

  func visit_string(self: *mut ValueBuilder, value: String) -> Result<(), Error> {
    (*self).value = Value::String(value);
    Result::Ok(())
  }

  func visit_seq<D: Decoder>(
    self: *mut ValueBuilder,
    decoder: *mut D,
  ) -> Result<(), Error> {
    let mut values = Vec::<Value>::new();
    while decoder.seq_has_next()? {
      let mut child = ValueBuilder::new();
      decoder.deserialize_any(&mut child)?;
      let value = child.into_value();
      match values.try_push(value) {
        Result::Ok(()) => {}
        Result::Err(_) => {
          return Result::Err(decoder.error(
            ErrorKind::AllocationFailed,
            "failed to allocate array",
          ));
        }
      }
    }
    (*self).value = Value::Array(values);
    Result::Ok(())
  }

  func visit_map<D: Decoder>(
    self: *mut ValueBuilder,
    decoder: *mut D,
  ) -> Result<(), Error> {
    let mut object = BTreeMap::<String, Value>::new();
    while decoder.map_next()? {
      let key = decoder.decode_str()?;
      if object.contains_key(&key) {
        return Result::Err(decoder.error(
          ErrorKind::DuplicateKey,
          "duplicate map key",
        ));
      }
      let mut child = ValueBuilder::new();
      decoder.deserialize_any(&mut child)?;
      let value = child.into_value();
      let _ = object.insert(key, value);
    }
    (*self).value = Value::Object(object);
    Result::Ok(())
  }
}

impl Deserialize for Value {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<Value, Error> {
    let mut builder = ValueBuilder::new();
    decoder.deserialize_any(&mut builder)?;
    Result::Ok(builder.into_value())
  }
}
