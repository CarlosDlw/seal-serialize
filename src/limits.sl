//! Resource limits for decoders and encoders.
//!
//! Limits bound the nesting depth, collection entry counts, string bytes, and
//! JSON number token bytes. Defaults protect against hostile input while
//! remaining generous for ordinary documents. Every format provides default
//! convenience functions and `*_with` variants that take explicit `Limits`.

module limits;

use std::default::Default;

/// Default maximum nesting depth for containers and wrapper values.
public const DEFAULT_MAX_DEPTH: usize = 128;

/// Default maximum number of elements, entries, or struct fields in a value.
public const DEFAULT_MAX_COLLECTION: usize = 1_048_576;

/// Default maximum UTF-8 byte length of a string or string key.
public const DEFAULT_MAX_STRING_BYTES: usize = 67_108_864;

/// Default maximum byte length of one JSON number token.
public const DEFAULT_MAX_NUMBER_BYTES: usize = 4_096;

/// Resource limits applied while encoding and decoding.
///
/// All fields are public so callers can build custom limits directly. Zero is a
/// valid limit: it permits empty strings and collections, and scalars at depth
/// zero, while rejecting anything larger. The same limits apply to encoding,
/// decoding, and skipped unknown fields.
public struct Limits {
  /// Maximum nesting depth of sequences, maps, structs, enum variants,
  /// `Option`, and `Result`. A root scalar has depth zero.
  public max_depth: usize,
  /// Maximum number of elements in a sequence, entries in a map, fields in a
  /// struct, or elements in a set.
  public max_collection: usize,
  /// Maximum UTF-8 byte length of one string, string key, struct field name, or
  /// enum variant name.
  public max_string_bytes: usize,
  /// Maximum byte length of one JSON number token.
  public max_number_bytes: usize,
}

impl Copy for Limits {}

impl Clone for Limits {
  func clone(self: *Limits) -> Limits {
    *self
  }
}

impl PartialEq for Limits {
  func eq(self: *Limits, other: *Limits) -> bool {
    (*self).max_depth == (*other).max_depth
      && (*self).max_collection == (*other).max_collection
      && (*self).max_string_bytes == (*other).max_string_bytes
      && (*self).max_number_bytes == (*other).max_number_bytes
  }
}

impl Eq for Limits {}

impl Default for Limits {
  func default() -> Limits {
    Limits::new()
  }
}

impl Limits {
  /// Creates limits with the documented defaults.
  public func new() -> Limits {
    Limits {
      max_depth: DEFAULT_MAX_DEPTH,
      max_collection: DEFAULT_MAX_COLLECTION,
      max_string_bytes: DEFAULT_MAX_STRING_BYTES,
      max_number_bytes: DEFAULT_MAX_NUMBER_BYTES,
    }
  }
}
