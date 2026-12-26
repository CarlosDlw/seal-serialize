//! Serialize and Deserialize for tuples of arity 1 through 16.
//!
//! Tuples use the sequence framing: exact length on decode and one
//! serializer call per element in declaration order.

module impls::tuple;

use de::Decoder;
use de::Deserialize;
use error::Error;
use error::ErrorKind;
use ser::Serialize;
use ser::Serializer;
use std::option::Option;
use std::result::Result;

impl<A: Serialize> Serialize for (A,) {
  func serialize<S: Serializer>(self: *(A,), serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_seq(Option::Some(1usize))?;
    <A as Serialize>::serialize(&(*self).0, serializer)?;
    serializer.serialize_seq_end()
  }
}

impl<A: Deserialize> Deserialize for (A,) {
  func deserialize<Dec: Decoder>(decoder: *mut Dec) -> Result<(A,), Error> {
    decoder.begin_seq()?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_0 = <A as Deserialize>::deserialize(decoder)?;
    if decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too many elements",
      ));
    }
    decoder.end_seq()?;
    Result::Ok((value_0,))
  }
}

impl<A: Serialize, B: Serialize> Serialize for (A, B) {
  func serialize<S: Serializer>(self: *(A, B), serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_seq(Option::Some(2usize))?;
    <A as Serialize>::serialize(&(*self).0, serializer)?;
    <B as Serialize>::serialize(&(*self).1, serializer)?;
    serializer.serialize_seq_end()
  }
}

impl<A: Deserialize, B: Deserialize> Deserialize for (A, B) {
  func deserialize<Dec: Decoder>(decoder: *mut Dec) -> Result<(A, B), Error> {
    decoder.begin_seq()?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_0 = <A as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_1 = <B as Deserialize>::deserialize(decoder)?;
    if decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too many elements",
      ));
    }
    decoder.end_seq()?;
    Result::Ok((value_0, value_1))
  }
}

impl<A: Serialize, B: Serialize, C: Serialize> Serialize for (A, B, C) {
  func serialize<S: Serializer>(self: *(A, B, C), serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_seq(Option::Some(3usize))?;
    <A as Serialize>::serialize(&(*self).0, serializer)?;
    <B as Serialize>::serialize(&(*self).1, serializer)?;
    <C as Serialize>::serialize(&(*self).2, serializer)?;
    serializer.serialize_seq_end()
  }
}

impl<A: Deserialize, B: Deserialize, C: Deserialize> Deserialize for (A, B, C) {
  func deserialize<Dec: Decoder>(decoder: *mut Dec) -> Result<(A, B, C), Error> {
    decoder.begin_seq()?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_0 = <A as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_1 = <B as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_2 = <C as Deserialize>::deserialize(decoder)?;
    if decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too many elements",
      ));
    }
    decoder.end_seq()?;
    Result::Ok((value_0, value_1, value_2))
  }
}

impl<A: Serialize, B: Serialize, C: Serialize, D: Serialize> Serialize for (A, B, C, D) {
  func serialize<S: Serializer>(self: *(A, B, C, D), serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_seq(Option::Some(4usize))?;
    <A as Serialize>::serialize(&(*self).0, serializer)?;
    <B as Serialize>::serialize(&(*self).1, serializer)?;
    <C as Serialize>::serialize(&(*self).2, serializer)?;
    <D as Serialize>::serialize(&(*self).3, serializer)?;
    serializer.serialize_seq_end()
  }
}

impl<A: Deserialize, B: Deserialize, C: Deserialize, D: Deserialize> Deserialize for (A, B, C, D) {
  func deserialize<Dec: Decoder>(decoder: *mut Dec) -> Result<(A, B, C, D), Error> {
    decoder.begin_seq()?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_0 = <A as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_1 = <B as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_2 = <C as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_3 = <D as Deserialize>::deserialize(decoder)?;
    if decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too many elements",
      ));
    }
    decoder.end_seq()?;
    Result::Ok((value_0, value_1, value_2, value_3))
  }
}

impl<A: Serialize, B: Serialize, C: Serialize, D: Serialize, E: Serialize> Serialize for (A, B, C, D, E) {
  func serialize<S: Serializer>(self: *(A, B, C, D, E), serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_seq(Option::Some(5usize))?;
    <A as Serialize>::serialize(&(*self).0, serializer)?;
    <B as Serialize>::serialize(&(*self).1, serializer)?;
    <C as Serialize>::serialize(&(*self).2, serializer)?;
    <D as Serialize>::serialize(&(*self).3, serializer)?;
    <E as Serialize>::serialize(&(*self).4, serializer)?;
    serializer.serialize_seq_end()
  }
}

impl<A: Deserialize, B: Deserialize, C: Deserialize, D: Deserialize, E: Deserialize> Deserialize for (A, B, C, D, E) {
  func deserialize<Dec: Decoder>(decoder: *mut Dec) -> Result<(A, B, C, D, E), Error> {
    decoder.begin_seq()?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_0 = <A as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_1 = <B as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_2 = <C as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_3 = <D as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_4 = <E as Deserialize>::deserialize(decoder)?;
    if decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too many elements",
      ));
    }
    decoder.end_seq()?;
    Result::Ok((value_0, value_1, value_2, value_3, value_4))
  }
}

impl<A: Serialize, B: Serialize, C: Serialize, D: Serialize, E: Serialize, F: Serialize> Serialize for (A, B, C, D, E, F) {
  func serialize<S: Serializer>(self: *(A, B, C, D, E, F), serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_seq(Option::Some(6usize))?;
    <A as Serialize>::serialize(&(*self).0, serializer)?;
    <B as Serialize>::serialize(&(*self).1, serializer)?;
    <C as Serialize>::serialize(&(*self).2, serializer)?;
    <D as Serialize>::serialize(&(*self).3, serializer)?;
    <E as Serialize>::serialize(&(*self).4, serializer)?;
    <F as Serialize>::serialize(&(*self).5, serializer)?;
    serializer.serialize_seq_end()
  }
}

impl<A: Deserialize, B: Deserialize, C: Deserialize, D: Deserialize, E: Deserialize, F: Deserialize> Deserialize for (A, B, C, D, E, F) {
  func deserialize<Dec: Decoder>(decoder: *mut Dec) -> Result<(A, B, C, D, E, F), Error> {
    decoder.begin_seq()?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_0 = <A as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_1 = <B as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_2 = <C as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_3 = <D as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_4 = <E as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_5 = <F as Deserialize>::deserialize(decoder)?;
    if decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too many elements",
      ));
    }
    decoder.end_seq()?;
    Result::Ok((value_0, value_1, value_2, value_3, value_4, value_5))
  }
}

impl<A: Serialize, B: Serialize, C: Serialize, D: Serialize, E: Serialize, F: Serialize, G: Serialize> Serialize for (A, B, C, D, E, F, G) {
  func serialize<S: Serializer>(self: *(A, B, C, D, E, F, G), serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_seq(Option::Some(7usize))?;
    <A as Serialize>::serialize(&(*self).0, serializer)?;
    <B as Serialize>::serialize(&(*self).1, serializer)?;
    <C as Serialize>::serialize(&(*self).2, serializer)?;
    <D as Serialize>::serialize(&(*self).3, serializer)?;
    <E as Serialize>::serialize(&(*self).4, serializer)?;
    <F as Serialize>::serialize(&(*self).5, serializer)?;
    <G as Serialize>::serialize(&(*self).6, serializer)?;
    serializer.serialize_seq_end()
  }
}

impl<A: Deserialize, B: Deserialize, C: Deserialize, D: Deserialize, E: Deserialize, F: Deserialize, G: Deserialize> Deserialize for (A, B, C, D, E, F, G) {
  func deserialize<Dec: Decoder>(decoder: *mut Dec) -> Result<(A, B, C, D, E, F, G), Error> {
    decoder.begin_seq()?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_0 = <A as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_1 = <B as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_2 = <C as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_3 = <D as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_4 = <E as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_5 = <F as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_6 = <G as Deserialize>::deserialize(decoder)?;
    if decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too many elements",
      ));
    }
    decoder.end_seq()?;
    Result::Ok((value_0, value_1, value_2, value_3, value_4, value_5, value_6))
  }
}

impl<A: Serialize, B: Serialize, C: Serialize, D: Serialize, E: Serialize, F: Serialize, G: Serialize, H: Serialize> Serialize for (A, B, C, D, E, F, G, H) {
  func serialize<S: Serializer>(self: *(A, B, C, D, E, F, G, H), serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_seq(Option::Some(8usize))?;
    <A as Serialize>::serialize(&(*self).0, serializer)?;
    <B as Serialize>::serialize(&(*self).1, serializer)?;
    <C as Serialize>::serialize(&(*self).2, serializer)?;
    <D as Serialize>::serialize(&(*self).3, serializer)?;
    <E as Serialize>::serialize(&(*self).4, serializer)?;
    <F as Serialize>::serialize(&(*self).5, serializer)?;
    <G as Serialize>::serialize(&(*self).6, serializer)?;
    <H as Serialize>::serialize(&(*self).7, serializer)?;
    serializer.serialize_seq_end()
  }
}

impl<A: Deserialize, B: Deserialize, C: Deserialize, D: Deserialize, E: Deserialize, F: Deserialize, G: Deserialize, H: Deserialize> Deserialize for (A, B, C, D, E, F, G, H) {
  func deserialize<Dec: Decoder>(decoder: *mut Dec) -> Result<(A, B, C, D, E, F, G, H), Error> {
    decoder.begin_seq()?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_0 = <A as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_1 = <B as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_2 = <C as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_3 = <D as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_4 = <E as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_5 = <F as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_6 = <G as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_7 = <H as Deserialize>::deserialize(decoder)?;
    if decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too many elements",
      ));
    }
    decoder.end_seq()?;
    Result::Ok((value_0, value_1, value_2, value_3, value_4, value_5, value_6, value_7))
  }
}

impl<A: Serialize, B: Serialize, C: Serialize, D: Serialize, E: Serialize, F: Serialize, G: Serialize, H: Serialize, I: Serialize> Serialize for (A, B, C, D, E, F, G, H, I) {
  func serialize<S: Serializer>(self: *(A, B, C, D, E, F, G, H, I), serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_seq(Option::Some(9usize))?;
    <A as Serialize>::serialize(&(*self).0, serializer)?;
    <B as Serialize>::serialize(&(*self).1, serializer)?;
    <C as Serialize>::serialize(&(*self).2, serializer)?;
    <D as Serialize>::serialize(&(*self).3, serializer)?;
    <E as Serialize>::serialize(&(*self).4, serializer)?;
    <F as Serialize>::serialize(&(*self).5, serializer)?;
    <G as Serialize>::serialize(&(*self).6, serializer)?;
    <H as Serialize>::serialize(&(*self).7, serializer)?;
    <I as Serialize>::serialize(&(*self).8, serializer)?;
    serializer.serialize_seq_end()
  }
}

impl<A: Deserialize, B: Deserialize, C: Deserialize, D: Deserialize, E: Deserialize, F: Deserialize, G: Deserialize, H: Deserialize, I: Deserialize> Deserialize for (A, B, C, D, E, F, G, H, I) {
  func deserialize<Dec: Decoder>(decoder: *mut Dec) -> Result<(A, B, C, D, E, F, G, H, I), Error> {
    decoder.begin_seq()?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_0 = <A as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_1 = <B as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_2 = <C as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_3 = <D as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_4 = <E as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_5 = <F as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_6 = <G as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_7 = <H as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_8 = <I as Deserialize>::deserialize(decoder)?;
    if decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too many elements",
      ));
    }
    decoder.end_seq()?;
    Result::Ok((value_0, value_1, value_2, value_3, value_4, value_5, value_6, value_7, value_8))
  }
}

impl<A: Serialize, B: Serialize, C: Serialize, D: Serialize, E: Serialize, F: Serialize, G: Serialize, H: Serialize, I: Serialize, J: Serialize> Serialize for (A, B, C, D, E, F, G, H, I, J) {
  func serialize<S: Serializer>(self: *(A, B, C, D, E, F, G, H, I, J), serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_seq(Option::Some(10usize))?;
    <A as Serialize>::serialize(&(*self).0, serializer)?;
    <B as Serialize>::serialize(&(*self).1, serializer)?;
    <C as Serialize>::serialize(&(*self).2, serializer)?;
    <D as Serialize>::serialize(&(*self).3, serializer)?;
    <E as Serialize>::serialize(&(*self).4, serializer)?;
    <F as Serialize>::serialize(&(*self).5, serializer)?;
    <G as Serialize>::serialize(&(*self).6, serializer)?;
    <H as Serialize>::serialize(&(*self).7, serializer)?;
    <I as Serialize>::serialize(&(*self).8, serializer)?;
    <J as Serialize>::serialize(&(*self).9, serializer)?;
    serializer.serialize_seq_end()
  }
}

impl<A: Deserialize, B: Deserialize, C: Deserialize, D: Deserialize, E: Deserialize, F: Deserialize, G: Deserialize, H: Deserialize, I: Deserialize, J: Deserialize> Deserialize for (A, B, C, D, E, F, G, H, I, J) {
  func deserialize<Dec: Decoder>(decoder: *mut Dec) -> Result<(A, B, C, D, E, F, G, H, I, J), Error> {
    decoder.begin_seq()?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_0 = <A as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_1 = <B as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_2 = <C as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_3 = <D as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_4 = <E as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_5 = <F as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_6 = <G as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_7 = <H as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_8 = <I as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_9 = <J as Deserialize>::deserialize(decoder)?;
    if decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too many elements",
      ));
    }
    decoder.end_seq()?;
    Result::Ok((value_0, value_1, value_2, value_3, value_4, value_5, value_6, value_7, value_8, value_9))
  }
}

impl<A: Serialize, B: Serialize, C: Serialize, D: Serialize, E: Serialize, F: Serialize, G: Serialize, H: Serialize, I: Serialize, J: Serialize, K: Serialize> Serialize for (A, B, C, D, E, F, G, H, I, J, K) {
  func serialize<S: Serializer>(self: *(A, B, C, D, E, F, G, H, I, J, K), serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_seq(Option::Some(11usize))?;
    <A as Serialize>::serialize(&(*self).0, serializer)?;
    <B as Serialize>::serialize(&(*self).1, serializer)?;
    <C as Serialize>::serialize(&(*self).2, serializer)?;
    <D as Serialize>::serialize(&(*self).3, serializer)?;
    <E as Serialize>::serialize(&(*self).4, serializer)?;
    <F as Serialize>::serialize(&(*self).5, serializer)?;
    <G as Serialize>::serialize(&(*self).6, serializer)?;
    <H as Serialize>::serialize(&(*self).7, serializer)?;
    <I as Serialize>::serialize(&(*self).8, serializer)?;
    <J as Serialize>::serialize(&(*self).9, serializer)?;
    <K as Serialize>::serialize(&(*self).10, serializer)?;
    serializer.serialize_seq_end()
  }
}

impl<A: Deserialize, B: Deserialize, C: Deserialize, D: Deserialize, E: Deserialize, F: Deserialize, G: Deserialize, H: Deserialize, I: Deserialize, J: Deserialize, K: Deserialize> Deserialize for (A, B, C, D, E, F, G, H, I, J, K) {
  func deserialize<Dec: Decoder>(decoder: *mut Dec) -> Result<(A, B, C, D, E, F, G, H, I, J, K), Error> {
    decoder.begin_seq()?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_0 = <A as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_1 = <B as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_2 = <C as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_3 = <D as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_4 = <E as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_5 = <F as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_6 = <G as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_7 = <H as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_8 = <I as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_9 = <J as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_10 = <K as Deserialize>::deserialize(decoder)?;
    if decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too many elements",
      ));
    }
    decoder.end_seq()?;
    Result::Ok((value_0, value_1, value_2, value_3, value_4, value_5, value_6, value_7, value_8, value_9, value_10))
  }
}

impl<A: Serialize, B: Serialize, C: Serialize, D: Serialize, E: Serialize, F: Serialize, G: Serialize, H: Serialize, I: Serialize, J: Serialize, K: Serialize, L: Serialize> Serialize for (A, B, C, D, E, F, G, H, I, J, K, L) {
  func serialize<S: Serializer>(self: *(A, B, C, D, E, F, G, H, I, J, K, L), serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_seq(Option::Some(12usize))?;
    <A as Serialize>::serialize(&(*self).0, serializer)?;
    <B as Serialize>::serialize(&(*self).1, serializer)?;
    <C as Serialize>::serialize(&(*self).2, serializer)?;
    <D as Serialize>::serialize(&(*self).3, serializer)?;
    <E as Serialize>::serialize(&(*self).4, serializer)?;
    <F as Serialize>::serialize(&(*self).5, serializer)?;
    <G as Serialize>::serialize(&(*self).6, serializer)?;
    <H as Serialize>::serialize(&(*self).7, serializer)?;
    <I as Serialize>::serialize(&(*self).8, serializer)?;
    <J as Serialize>::serialize(&(*self).9, serializer)?;
    <K as Serialize>::serialize(&(*self).10, serializer)?;
    <L as Serialize>::serialize(&(*self).11, serializer)?;
    serializer.serialize_seq_end()
  }
}

impl<A: Deserialize, B: Deserialize, C: Deserialize, D: Deserialize, E: Deserialize, F: Deserialize, G: Deserialize, H: Deserialize, I: Deserialize, J: Deserialize, K: Deserialize, L: Deserialize> Deserialize for (A, B, C, D, E, F, G, H, I, J, K, L) {
  func deserialize<Dec: Decoder>(decoder: *mut Dec) -> Result<(A, B, C, D, E, F, G, H, I, J, K, L), Error> {
    decoder.begin_seq()?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_0 = <A as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_1 = <B as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_2 = <C as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_3 = <D as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_4 = <E as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_5 = <F as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_6 = <G as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_7 = <H as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_8 = <I as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_9 = <J as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_10 = <K as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_11 = <L as Deserialize>::deserialize(decoder)?;
    if decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too many elements",
      ));
    }
    decoder.end_seq()?;
    Result::Ok((value_0, value_1, value_2, value_3, value_4, value_5, value_6, value_7, value_8, value_9, value_10, value_11))
  }
}

impl<A: Serialize, B: Serialize, C: Serialize, D: Serialize, E: Serialize, F: Serialize, G: Serialize, H: Serialize, I: Serialize, J: Serialize, K: Serialize, L: Serialize, M: Serialize> Serialize for (A, B, C, D, E, F, G, H, I, J, K, L, M) {
  func serialize<S: Serializer>(self: *(A, B, C, D, E, F, G, H, I, J, K, L, M), serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_seq(Option::Some(13usize))?;
    <A as Serialize>::serialize(&(*self).0, serializer)?;
    <B as Serialize>::serialize(&(*self).1, serializer)?;
    <C as Serialize>::serialize(&(*self).2, serializer)?;
    <D as Serialize>::serialize(&(*self).3, serializer)?;
    <E as Serialize>::serialize(&(*self).4, serializer)?;
    <F as Serialize>::serialize(&(*self).5, serializer)?;
    <G as Serialize>::serialize(&(*self).6, serializer)?;
    <H as Serialize>::serialize(&(*self).7, serializer)?;
    <I as Serialize>::serialize(&(*self).8, serializer)?;
    <J as Serialize>::serialize(&(*self).9, serializer)?;
    <K as Serialize>::serialize(&(*self).10, serializer)?;
    <L as Serialize>::serialize(&(*self).11, serializer)?;
    <M as Serialize>::serialize(&(*self).12, serializer)?;
    serializer.serialize_seq_end()
  }
}

impl<A: Deserialize, B: Deserialize, C: Deserialize, D: Deserialize, E: Deserialize, F: Deserialize, G: Deserialize, H: Deserialize, I: Deserialize, J: Deserialize, K: Deserialize, L: Deserialize, M: Deserialize> Deserialize for (A, B, C, D, E, F, G, H, I, J, K, L, M) {
  func deserialize<Dec: Decoder>(decoder: *mut Dec) -> Result<(A, B, C, D, E, F, G, H, I, J, K, L, M), Error> {
    decoder.begin_seq()?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_0 = <A as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_1 = <B as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_2 = <C as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_3 = <D as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_4 = <E as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_5 = <F as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_6 = <G as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_7 = <H as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_8 = <I as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_9 = <J as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_10 = <K as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_11 = <L as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_12 = <M as Deserialize>::deserialize(decoder)?;
    if decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too many elements",
      ));
    }
    decoder.end_seq()?;
    Result::Ok((value_0, value_1, value_2, value_3, value_4, value_5, value_6, value_7, value_8, value_9, value_10, value_11, value_12))
  }
}

impl<A: Serialize, B: Serialize, C: Serialize, D: Serialize, E: Serialize, F: Serialize, G: Serialize, H: Serialize, I: Serialize, J: Serialize, K: Serialize, L: Serialize, M: Serialize, N: Serialize> Serialize for (A, B, C, D, E, F, G, H, I, J, K, L, M, N) {
  func serialize<S: Serializer>(self: *(A, B, C, D, E, F, G, H, I, J, K, L, M, N), serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_seq(Option::Some(14usize))?;
    <A as Serialize>::serialize(&(*self).0, serializer)?;
    <B as Serialize>::serialize(&(*self).1, serializer)?;
    <C as Serialize>::serialize(&(*self).2, serializer)?;
    <D as Serialize>::serialize(&(*self).3, serializer)?;
    <E as Serialize>::serialize(&(*self).4, serializer)?;
    <F as Serialize>::serialize(&(*self).5, serializer)?;
    <G as Serialize>::serialize(&(*self).6, serializer)?;
    <H as Serialize>::serialize(&(*self).7, serializer)?;
    <I as Serialize>::serialize(&(*self).8, serializer)?;
    <J as Serialize>::serialize(&(*self).9, serializer)?;
    <K as Serialize>::serialize(&(*self).10, serializer)?;
    <L as Serialize>::serialize(&(*self).11, serializer)?;
    <M as Serialize>::serialize(&(*self).12, serializer)?;
    <N as Serialize>::serialize(&(*self).13, serializer)?;
    serializer.serialize_seq_end()
  }
}

impl<A: Deserialize, B: Deserialize, C: Deserialize, D: Deserialize, E: Deserialize, F: Deserialize, G: Deserialize, H: Deserialize, I: Deserialize, J: Deserialize, K: Deserialize, L: Deserialize, M: Deserialize, N: Deserialize> Deserialize for (A, B, C, D, E, F, G, H, I, J, K, L, M, N) {
  func deserialize<Dec: Decoder>(decoder: *mut Dec) -> Result<(A, B, C, D, E, F, G, H, I, J, K, L, M, N), Error> {
    decoder.begin_seq()?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_0 = <A as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_1 = <B as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_2 = <C as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_3 = <D as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_4 = <E as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_5 = <F as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_6 = <G as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_7 = <H as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_8 = <I as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_9 = <J as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_10 = <K as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_11 = <L as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_12 = <M as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_13 = <N as Deserialize>::deserialize(decoder)?;
    if decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too many elements",
      ));
    }
    decoder.end_seq()?;
    Result::Ok((value_0, value_1, value_2, value_3, value_4, value_5, value_6, value_7, value_8, value_9, value_10, value_11, value_12, value_13))
  }
}

impl<A: Serialize, B: Serialize, C: Serialize, D: Serialize, E: Serialize, F: Serialize, G: Serialize, H: Serialize, I: Serialize, J: Serialize, K: Serialize, L: Serialize, M: Serialize, N: Serialize, O: Serialize> Serialize for (A, B, C, D, E, F, G, H, I, J, K, L, M, N, O) {
  func serialize<S: Serializer>(self: *(A, B, C, D, E, F, G, H, I, J, K, L, M, N, O), serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_seq(Option::Some(15usize))?;
    <A as Serialize>::serialize(&(*self).0, serializer)?;
    <B as Serialize>::serialize(&(*self).1, serializer)?;
    <C as Serialize>::serialize(&(*self).2, serializer)?;
    <D as Serialize>::serialize(&(*self).3, serializer)?;
    <E as Serialize>::serialize(&(*self).4, serializer)?;
    <F as Serialize>::serialize(&(*self).5, serializer)?;
    <G as Serialize>::serialize(&(*self).6, serializer)?;
    <H as Serialize>::serialize(&(*self).7, serializer)?;
    <I as Serialize>::serialize(&(*self).8, serializer)?;
    <J as Serialize>::serialize(&(*self).9, serializer)?;
    <K as Serialize>::serialize(&(*self).10, serializer)?;
    <L as Serialize>::serialize(&(*self).11, serializer)?;
    <M as Serialize>::serialize(&(*self).12, serializer)?;
    <N as Serialize>::serialize(&(*self).13, serializer)?;
    <O as Serialize>::serialize(&(*self).14, serializer)?;
    serializer.serialize_seq_end()
  }
}

impl<A: Deserialize, B: Deserialize, C: Deserialize, D: Deserialize, E: Deserialize, F: Deserialize, G: Deserialize, H: Deserialize, I: Deserialize, J: Deserialize, K: Deserialize, L: Deserialize, M: Deserialize, N: Deserialize, O: Deserialize> Deserialize for (A, B, C, D, E, F, G, H, I, J, K, L, M, N, O) {
  func deserialize<Dec: Decoder>(decoder: *mut Dec) -> Result<(A, B, C, D, E, F, G, H, I, J, K, L, M, N, O), Error> {
    decoder.begin_seq()?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_0 = <A as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_1 = <B as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_2 = <C as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_3 = <D as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_4 = <E as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_5 = <F as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_6 = <G as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_7 = <H as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_8 = <I as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_9 = <J as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_10 = <K as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_11 = <L as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_12 = <M as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_13 = <N as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_14 = <O as Deserialize>::deserialize(decoder)?;
    if decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too many elements",
      ));
    }
    decoder.end_seq()?;
    Result::Ok((value_0, value_1, value_2, value_3, value_4, value_5, value_6, value_7, value_8, value_9, value_10, value_11, value_12, value_13, value_14))
  }
}

impl<A: Serialize, B: Serialize, C: Serialize, D: Serialize, E: Serialize, F: Serialize, G: Serialize, H: Serialize, I: Serialize, J: Serialize, K: Serialize, L: Serialize, M: Serialize, N: Serialize, O: Serialize, P: Serialize> Serialize for (A, B, C, D, E, F, G, H, I, J, K, L, M, N, O, P) {
  func serialize<S: Serializer>(self: *(A, B, C, D, E, F, G, H, I, J, K, L, M, N, O, P), serializer: *mut S) -> Result<(), Error> {
    serializer.serialize_seq(Option::Some(16usize))?;
    <A as Serialize>::serialize(&(*self).0, serializer)?;
    <B as Serialize>::serialize(&(*self).1, serializer)?;
    <C as Serialize>::serialize(&(*self).2, serializer)?;
    <D as Serialize>::serialize(&(*self).3, serializer)?;
    <E as Serialize>::serialize(&(*self).4, serializer)?;
    <F as Serialize>::serialize(&(*self).5, serializer)?;
    <G as Serialize>::serialize(&(*self).6, serializer)?;
    <H as Serialize>::serialize(&(*self).7, serializer)?;
    <I as Serialize>::serialize(&(*self).8, serializer)?;
    <J as Serialize>::serialize(&(*self).9, serializer)?;
    <K as Serialize>::serialize(&(*self).10, serializer)?;
    <L as Serialize>::serialize(&(*self).11, serializer)?;
    <M as Serialize>::serialize(&(*self).12, serializer)?;
    <N as Serialize>::serialize(&(*self).13, serializer)?;
    <O as Serialize>::serialize(&(*self).14, serializer)?;
    <P as Serialize>::serialize(&(*self).15, serializer)?;
    serializer.serialize_seq_end()
  }
}

impl<A: Deserialize, B: Deserialize, C: Deserialize, D: Deserialize, E: Deserialize, F: Deserialize, G: Deserialize, H: Deserialize, I: Deserialize, J: Deserialize, K: Deserialize, L: Deserialize, M: Deserialize, N: Deserialize, O: Deserialize, P: Deserialize> Deserialize for (A, B, C, D, E, F, G, H, I, J, K, L, M, N, O, P) {
  func deserialize<Dec: Decoder>(decoder: *mut Dec) -> Result<(A, B, C, D, E, F, G, H, I, J, K, L, M, N, O, P), Error> {
    decoder.begin_seq()?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_0 = <A as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_1 = <B as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_2 = <C as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_3 = <D as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_4 = <E as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_5 = <F as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_6 = <G as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_7 = <H as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_8 = <I as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_9 = <J as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_10 = <K as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_11 = <L as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_12 = <M as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_13 = <N as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_14 = <O as Deserialize>::deserialize(decoder)?;
    if !decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too few elements",
      ));
    }
    let value_15 = <P as Deserialize>::deserialize(decoder)?;
    if decoder.seq_has_next()? {
      return Result::Err(decoder.error(
        ErrorKind::Syntax,
        "tuple has too many elements",
      ));
    }
    decoder.end_seq()?;
    Result::Ok((value_0, value_1, value_2, value_3, value_4, value_5, value_6, value_7, value_8, value_9, value_10, value_11, value_12, value_13, value_14, value_15))
  }
}
