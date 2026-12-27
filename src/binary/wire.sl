//! Binary wire constants shared by the encoder and decoder.
//!
//! The format starts with the four-byte magic `SLSB` and a one-byte major
//! version. Every value is introduced by one tag byte; assigned tags are
//! checked strictly so unassigned bytes report `InvalidTag` instead of being
//! mistaken for a type mismatch.

module binary;

/// File magic identifying the canonical binary serialization format.
public const MAGIC: [u8; 4] = [0x53u8, 0x4Cu8, 0x53u8, 0x42u8];

/// Major version of the binary wire format produced by this library.
public const FORMAT_VERSION: u8 = 1u8;

const TAG_UNIT: u8 = 0x00u8;
const TAG_BOOL: u8 = 0x01u8;
const TAG_OPTION_NONE: u8 = 0x02u8;
const TAG_OPTION_SOME: u8 = 0x03u8;
const TAG_I8: u8 = 0x10u8;
const TAG_I16: u8 = 0x11u8;
const TAG_I32: u8 = 0x12u8;
const TAG_I64: u8 = 0x13u8;
const TAG_I128: u8 = 0x14u8;
const TAG_ISIZE: u8 = 0x15u8;
const TAG_U8: u8 = 0x18u8;
const TAG_U16: u8 = 0x19u8;
const TAG_U32: u8 = 0x1Au8;
const TAG_U64: u8 = 0x1Bu8;
const TAG_U128: u8 = 0x1Cu8;
const TAG_USIZE: u8 = 0x1Du8;
const TAG_F32: u8 = 0x20u8;
const TAG_F64: u8 = 0x21u8;
const TAG_CHAR: u8 = 0x22u8;
const TAG_STRING: u8 = 0x23u8;
const TAG_SEQ: u8 = 0x24u8;
const TAG_MAP: u8 = 0x25u8;
const TAG_STRUCT: u8 = 0x26u8;
const TAG_VARIANT: u8 = 0x27u8;

/// Reports whether `tag` is assigned by format version 1.
func is_assigned_tag(tag: u8) -> bool {
  if tag <= TAG_OPTION_SOME {
    return true;
  }
  if tag >= TAG_I8 && tag <= TAG_ISIZE {
    return true;
  }
  if tag >= TAG_U8 && tag <= TAG_USIZE {
    return true;
  }
  tag >= TAG_F32 && tag <= TAG_VARIANT
}
