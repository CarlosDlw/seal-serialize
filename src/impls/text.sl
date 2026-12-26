//! Serialize and Deserialize for text types.
//!
//! `str` is unsized, so it is serialize-only and borrows its UTF-8 bytes.
//! `String` owns decoded text and uses the decoder's fallible string builder.

module impls::text;

use de::Decoder;
use de::Deserialize;
use error::Error;
use ser::Serialize;
use ser::Serializer;
use std::result::Result;
use std::string::String;

impl Serialize for str {
  func serialize<S: Serializer>(self: *str, serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_str(self)
  }
}

impl Serialize for String {
  func serialize<S: Serializer>(self: *String, serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_str((*self).as_str())
  }
}

impl Deserialize for String {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<String, Error> {
    decoder.decode_str()
  }
}
