//! Strict JSON and canonical binary serialization for Seal.
//!
//! `seal-serialize` is a zero-dependency serialization library built on static
//! dispatch. Format-independent traits convert typed values to and from strict
//! RFC 8259 JSON and a deterministic, self-describing binary format. Every
//! fallible operation returns a typed [`Error`] with a byte offset, optional
//! JSON line and column, and a structural path.
//!
//! This foundation slice provides:
//!
//! - [`Limits`] with defaults and explicit resource bounds;
//! - [`Error`] and [`ErrorKind`] shared by every format;
//! - the package facade that re-exports the principal items.
//!
//! Later slices add the serialization traits, built-in implementations, JSON
//! and binary formats, derive macros, and the JSON value model.

public use error::Error;
public use error::ErrorKind;
public use limits::Limits;
