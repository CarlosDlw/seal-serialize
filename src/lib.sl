//! Strict JSON and canonical binary serialization for Seal.
//!
//! `seal-serialize` is a zero-dependency serialization library built on static
//! dispatch. Format-independent traits convert typed values to and from strict
//! RFC 8259 JSON and a deterministic, self-describing binary format. Every
//! fallible operation returns a typed [`Error`] with a byte offset, optional
//! JSON line and column, and a structural path.
//!
//! This slice provides:
//!
//! - [`Limits`] with defaults and explicit resource bounds;
//! - [`Error`] and [`ErrorKind`] shared by every format;
//! - [`Serialize`] / [`Serializer`] and [`Deserialize`] / [`Decoder`] traits;
//! - strict JSON encoding and decoding for scalars, strings, `Option`, `Result`,
//!   containers, named structs, tuple/unit framing, and enum variants;
//! - canonical binary encoding and decoding with the `SLSB` header, strict
//!   tags, canonical varints, exact scalar bit patterns, and UTF-8 strings;
//! - built-in implementations for tuples, arrays, slices, vectors, maps, sets,
//!   boxes, and shared references;
//! - the `Serialize` derive with `@rename_all`, `@rename`, `@skip`, and
//!   `@skip_serializing` helpers;
//! - the `Deserialize` derive with `@rename_all`, `@rename`, `@alias`, `@skip`,
//!   `@skip_deserializing`, `@default_value`, and `@deny_unknown_fields`
//!   helpers;
//! - the dynamic JSON value model (`json::Value`, `json::Number`, `parse`, and
//!   `parse_slice`) with sorted objects, categorized numbers, strict parsing,
//!   and `Serialize` / `Deserialize` support in JSON and binary;
//! - the package facade that re-exports the principal items.

public use error::Error;
public use error::ErrorKind;
public use limits::Limits;
public use ser::Serialize;
public use ser::Serializer;
public use ser::VariantShape;
public use de::Deserialize;
public use de::Decoder;
public use derive::serialize::Serialize;
public use derive::deserialize::Deserialize;
