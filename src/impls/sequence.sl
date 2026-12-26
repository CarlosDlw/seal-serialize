//! Serialize and Deserialize for slices, arrays, and vectors.
//!
//! Slices are serialize-only. Fixed arrays and vectors deserialize element by
//! element; arrays build storage with `MaybeUninit` and drop initialized
//! elements if any later element fails, while vectors grow with `try_push`.

module impls::sequence;

use de::Decoder;
use de::Deserialize;
use error::Error;
use error::ErrorKind;
use ser::Serialize;
use ser::Serializer;
use std::mem::MaybeUninit;
use std::option::Option;
use std::result::Result;
use std::vec::Vec;

impl<T: Serialize> Serialize for [T] {
  func serialize<S: Serializer>(
    self: *[T],
    serializer: *mut S,
  ) -> Result<(), Error> {
    let length = len(self);
    serializer.serialize_seq(Option::Some(length))?;
    let mut index: usize = 0;
    while index < length {
      let item = &(*self)[index];
      <T as Serialize>::serialize(item, serializer)?;
      index += 1usize;
    }
    serializer.serialize_seq_end()
  }
}

impl<T: Serialize, const N: usize> Serialize for [T; N] {
  func serialize<S: Serializer>(
    self: *[T; N],
    serializer: *mut S,
  ) -> Result<(), Error> {
    serializer.serialize_seq(Option::Some(N))?;
    let mut index: usize = 0;
    while index < N {
      let item = &(*self)[index];
      <T as Serialize>::serialize(item, serializer)?;
      index += 1usize;
    }
    serializer.serialize_seq_end()
  }
}

impl<T: Serialize> Serialize for Vec<T> {
  func serialize<S: Serializer>(
    self: *Vec<T>,
    serializer: *mut S,
  ) -> Result<(), Error> {
    let length = (*self).len();
    serializer.serialize_seq(Option::Some(length))?;
    let mut cursor = (*self).iter();
    while cursor.has_next() {
      let item = cursor.next();
      <T as Serialize>::serialize(item, serializer)?;
    }
    serializer.serialize_seq_end()
  }
}

impl<T: Deserialize> Deserialize for Vec<T> {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<Vec<T>, Error> {
    let mut values = Vec::<T>::new();
    decoder.begin_seq()?;
    while decoder.seq_has_next()? {
      let value = <T as Deserialize>::deserialize(decoder)?;
      match values.try_push(value) {
        Result::Ok(()) => {}
        Result::Err(_) => {
          return Result::Err(decoder.error(
            ErrorKind::AllocationFailed,
            "failed to allocate vector",
          ));
        }
      }
    }
    decoder.end_seq()?;
    Result::Ok(values)
  }
}

/// Drops already initialized array slots after a partial decode error.
func drop_initialized<T>(base: *raw mut T, count: usize) {
  let mut index: usize = 0;
  while index < count {
    unsafe {
      let value = base.add(index).read();
      drop(value);
    }
    index += 1usize;
  }
}

impl<T: Deserialize, const N: usize> Deserialize for [T; N] {
  func deserialize<D: Decoder>(decoder: *mut D) -> Result<[T; N], Error> {
    decoder.begin_seq()?;
    let mut storage: MaybeUninit<[T; N]> = MaybeUninit::uninit();
    let base = unsafe { storage.as_mut_ptr() as *raw mut T };
    let mut initialized: usize = 0;
    let mut index: usize = 0;
    while index < N {
      match decoder.seq_has_next() {
        Result::Ok(true) => {}
        Result::Ok(false) => {
          drop_initialized(base, initialized);
          return Result::Err(decoder.error(
            ErrorKind::Syntax,
            "array has too few elements",
          ));
        }
        Result::Err(error) => {
          drop_initialized(base, initialized);
          return Result::Err(error);
        }
      }
      match <T as Deserialize>::deserialize(decoder) {
        Result::Ok(value) => {
          unsafe {
            base.add(index).write(value);
          }
          initialized += 1usize;
        }
        Result::Err(error) => {
          drop_initialized(base, initialized);
          return Result::Err(error);
        }
      }
      index += 1usize;
    }
    match decoder.seq_has_next() {
      Result::Ok(true) => {
        drop_initialized(base, initialized);
        return Result::Err(decoder.error(
          ErrorKind::Syntax,
          "array has too many elements",
        ));
      }
      Result::Ok(false) => {}
      Result::Err(error) => {
        drop_initialized(base, initialized);
        return Result::Err(error);
      }
    }
    match decoder.end_seq() {
      Result::Ok(()) => {}
      Result::Err(error) => {
        drop_initialized(base, initialized);
        return Result::Err(error);
      }
    }
    let array: [T; N] = unsafe { storage.assume_init() };
    Result::Ok(array)
  }
}
