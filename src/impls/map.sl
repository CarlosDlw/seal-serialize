//! Serialize and Deserialize for hash and ordered maps.
//!
//! Maps use map framing: each entry writes its key and value in sequence.
//! Hash map output follows the table's slot order; ordered map output follows
//! ascending key order. Decoding rejects duplicate keys with `DuplicateKey`.

module impls::map;

use core::cmp::Eq;
use core::cmp::Ord;
use core::hash::Hash;
use de::Decoder;
use de::Deserialize;
use error::Error;
use error::ErrorKind;
use ser::Serialize;
use ser::Serializer;
use std::btreemap::BTreeMap;
use std::hashmap::HashMap;
use std::option::Option;
use std::result::Result;

impl<K: Serialize + Eq + Hash, V: Serialize> Serialize for HashMap<K, V> {
  func serialize<S: Serializer>(
    self: *HashMap<K, V>,
    serializer: *mut S,
  ) -> Result<(), Error> {
    serializer.serialize_map(Option::Some((*self).len()))?;
    let mut cursor = (*self).iter();
    while cursor.has_next() {
      let pair = cursor.next();
      <K as Serialize>::serialize(pair.0, serializer)?;
      <V as Serialize>::serialize(pair.1, serializer)?;
    }
    serializer.serialize_map_end()
  }
}

impl<K: Deserialize + Eq + Hash, V: Deserialize> Deserialize for HashMap<K, V> {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<HashMap<K, V>, Error> {
    let mut map = HashMap::<K, V>::new();
    decoder.begin_map()?;
    while decoder.map_next()? {
      let key = <K as Deserialize>::deserialize(decoder)?;
      if map.contains_key(&key) {
        return Result::Err(decoder.error(
          ErrorKind::DuplicateKey,
          "duplicate map key",
        ));
      }
      let value = <V as Deserialize>::deserialize(decoder)?;
      map.insert(key, value);
    }
    decoder.end_map()?;
    Result::Ok(map)
  }
}

impl<K: Serialize + Ord, V: Serialize> Serialize for BTreeMap<K, V> {
  func serialize<S: Serializer>(
    self: *BTreeMap<K, V>,
    serializer: *mut S,
  ) -> Result<(), Error> {
    serializer.serialize_map(Option::Some((*self).len()))?;
    let mut cursor = (*self).iter();
    while cursor.has_next() {
      let pair = cursor.next();
      <K as Serialize>::serialize(pair.0, serializer)?;
      <V as Serialize>::serialize(pair.1, serializer)?;
    }
    serializer.serialize_map_end()
  }
}

impl<K: Deserialize + Ord, V: Deserialize> Deserialize for BTreeMap<K, V> {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<BTreeMap<K, V>, Error> {
    let mut map = BTreeMap::<K, V>::new();
    decoder.begin_map()?;
    while decoder.map_next()? {
      let key = <K as Deserialize>::deserialize(decoder)?;
      if map.contains_key(&key) {
        return Result::Err(decoder.error(
          ErrorKind::DuplicateKey,
          "duplicate map key",
        ));
      }
      let value = <V as Deserialize>::deserialize(decoder)?;
      map.insert(key, value);
    }
    decoder.end_map()?;
    Result::Ok(map)
  }
}
