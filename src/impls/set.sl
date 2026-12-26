//! Serialize and Deserialize for hash and ordered sets.
//!
//! Sets use sequence framing. Hash set output follows table slot order; ordered
//! set output follows ascending element order. Decoding rejects a duplicate
//! element with `DuplicateKey` at the element path.

module impls::set;

use core::cmp::Eq;
use core::cmp::Ord;
use core::hash::Hash;
use de::Decoder;
use de::Deserialize;
use error::Error;
use error::ErrorKind;
use ser::Serialize;
use ser::Serializer;
use std::btreeset::BTreeSet;
use std::hashset::HashSet;
use std::option::Option;
use std::result::Result;

impl<T: Serialize + Eq + Hash> Serialize for HashSet<T> {
  func serialize<S: Serializer>(
    self: *HashSet<T>,
    serializer: *mut S,
  ) -> Result<(), Error> {
    serializer.serialize_seq(Option::Some((*self).len()))?;
    let mut cursor = (*self).iter();
    while cursor.has_next() {
      let item = cursor.next();
      <T as Serialize>::serialize(item, serializer)?;
    }
    serializer.serialize_seq_end()
  }
}

impl<T: Deserialize + Eq + Hash> Deserialize for HashSet<T> {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<HashSet<T>, Error> {
    let mut set = HashSet::<T>::new();
    decoder.begin_seq()?;
    while decoder.seq_has_next()? {
      let value = <T as Deserialize>::deserialize(decoder)?;
      if !set.insert(value) {
        return Result::Err(decoder.error(
          ErrorKind::DuplicateKey,
          "duplicate set element",
        ));
      }
    }
    decoder.end_seq()?;
    Result::Ok(set)
  }
}

impl<T: Serialize + Ord> Serialize for BTreeSet<T> {
  func serialize<S: Serializer>(
    self: *BTreeSet<T>,
    serializer: *mut S,
  ) -> Result<(), Error> {
    serializer.serialize_seq(Option::Some((*self).len()))?;
    let mut cursor = (*self).iter();
    while cursor.has_next() {
      let item = cursor.next();
      <T as Serialize>::serialize(item, serializer)?;
    }
    serializer.serialize_seq_end()
  }
}

impl<T: Deserialize + Ord> Deserialize for BTreeSet<T> {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<BTreeSet<T>, Error> {
    let mut set = BTreeSet::<T>::new();
    decoder.begin_seq()?;
    while decoder.seq_has_next()? {
      let value = <T as Deserialize>::deserialize(decoder)?;
      if !set.insert(value) {
        return Result::Err(decoder.error(
          ErrorKind::DuplicateKey,
          "duplicate set element",
        ));
      }
    }
    decoder.end_seq()?;
    Result::Ok(set)
  }
}
