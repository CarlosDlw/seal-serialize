//! Shared helper parsing and naming rules for the serialization derives.
//!
//! A derive owns a set of helper attributes. It reads only its own helpers and
//! ignores helpers another derive in the same group owns, so the standard
//! `Default` derive and this library can share one declaration. Every helper
//! failure is reported at the helper's own span.

module derive::helpers;

use std::supermacro::DeriveInput;
use std::supermacro::Diagnostic;
use std::supermacro::MemberRef;
use std::supermacro::Node;
use std::option::Option;
use std::result::Result;
use std::str::from_utf8_checked;
use std::string::String;
use std::vec::Vec;

const LOWER_LETTERS: [char; 26] = [
  'a',
  'b',
  'c',
  'd',
  'e',
  'f',
  'g',
  'h',
  'i',
  'j',
  'k',
  'l',
  'm',
  'n',
  'o',
  'p',
  'q',
  'r',
  's',
  't',
  'u',
  'v',
  'w',
  'x',
  'y',
  'z',
];

const UPPER_LETTERS: [char; 26] = [
  'A',
  'B',
  'C',
  'D',
  'E',
  'F',
  'G',
  'H',
  'I',
  'J',
  'K',
  'L',
  'M',
  'N',
  'O',
  'P',
  'Q',
  'R',
  'S',
  'T',
  'U',
  'V',
  'W',
  'X',
  'Y',
  'Z',
];

/// The case conversion selected by `@rename_all`.
internal enum RenameRule {
  /// Lowercase every ASCII letter, keeping separators.
  Lower,
  /// Uppercase every ASCII letter, keeping separators.
  Upper,
  /// Lowercase words joined by `_`.
  Snake,
  /// Uppercase words joined by `_`.
  ScreamingSnake,
  /// Lowercase the first word and capitalize later words.
  Camel,
  /// Capitalize every word.
  Pascal,
  /// Lowercase words joined by `-`.
  Kebab,
  /// Uppercase words joined by `-`.
  ScreamingKebab,
}

// A rule is one tag, so copying it copies no data.
impl Copy for RenameRule {}

impl Clone for RenameRule {
  func clone(self: *RenameRule) -> RenameRule {
    *self
  }
}

/// A parsed `@rename_all` helper.
internal struct RenameAll {
  rule: RenameRule,
  span: usize,
}

// A parsed item helper keeps only a rule and a span.
impl Copy for RenameAll {}

impl Clone for RenameAll {
  func clone(self: *RenameAll) -> RenameAll {
    *self
  }
}

impl RenameAll {
  /// Returns the rule.
  internal func rule(self: *RenameAll) -> RenameRule {
    (*self).rule
  }

  /// Returns the helper's span.
  internal func span(self: *RenameAll) -> usize {
    (*self).span
  }
}

/// The effective output name and skip state of one member.
internal struct NamePlan {
  text: String,
  origin_span: usize,
  skipped: bool,
}

impl NamePlan {
  /// Returns the serialized name.
  @macro_helper
  internal func name(self: *NamePlan) -> *str {
    (*self).text.as_str()
  }

  /// Returns the helper span that decided the name, or `0` for the written name.
  internal func origin_span(self: *NamePlan) -> usize {
    (*self).origin_span
  }

  /// Returns whether the member is omitted from output.
  internal func skipped(self: *NamePlan) -> bool {
    (*self).skipped
  }
}

/// One already registered serialized name.
internal struct SeenName {
  text: String,
  span: usize,
}

/// The serialized names seen so far in one namespace.
internal struct NameRegistry {
  names: Vec<SeenName>,
}

impl NameRegistry {
  /// Creates an empty registry.
  internal func new() -> NameRegistry {
    NameRegistry { names: Vec::<SeenName>::new() }
  }

  /// Registers `name`, or reports the member that already claimed it.
  @macro_helper
  internal func add(
    self: *mut NameRegistry,
    name: *str,
    span: usize,
    fallback: usize,
  ) -> Result<(), Diagnostic> {
    let count = (*self).names.len();
    let mut index: usize = 0;
    while index < count {
      let slice = (*self).names.as_slice();
      if slice[index].text.as_str() == name {
        let mut at = span;
        if at == 0 {
          at = slice[index].span;
        }
        if at == 0 {
          at = fallback;
        }
        let mut message = String::new();
        message.push_str("duplicate serialized name `");
        message.push_str(name);
        message.push_str("`: rename one of the conflicting members");
        return Result::Err(Diagnostic::error(at, message.as_str()));
      }
      index += 1;
    }
    let mut owned = String::new();
    owned.push_str(name);
    (*self).names.push(SeenName { text: owned, span: span });
    Result::Ok(())
  }
}

/// Reads the item's `@rename_all` helper, if it wrote one.
@macro_helper
internal func item_rename_all(input: DeriveInput) -> Result<Option<RenameAll>, Diagnostic> {
  let list = input.helpers(MemberRef::Item());
  let mut found: Option<RenameAll> = Option::None;
  let mut index: usize = 0;
  while index < list.len() {
    let attribute = list.at(index);
    if attribute.path().text() == "rename_all" {
      if match found {
        Option::Some(_) => true,
        Option::None => false,
      } {
        return Result::Err(Diagnostic::error(
          attribute.span(),
          "`@rename_all` appears more than once on this declaration",
        ));
      }
      let arguments = attribute.arguments();
      if arguments.len() != 1 {
        return Result::Err(Diagnostic::error(
          attribute.span(),
          "`@rename_all` expects one string literal case name",
        ));
      }
      let case_name = decode_string_literal(arguments.at(0).text(), attribute.span())?;
      let rule = match parse_rule(case_name.as_str()) {
        Option::Some(value) => value,
        Option::None => {
          return Result::Err(Diagnostic::error(
            attribute.span(),
            "unknown `@rename_all` case: expected lowercase, UPPERCASE, snake_case, SCREAMING_SNAKE_CASE, camelCase, PascalCase, kebab-case, or SCREAMING-KEBAB-CASE",
          ));
        }
      };
      found = Option::Some(RenameAll { rule: rule, span: attribute.span() });
    }
    index += 1;
  }
  Result::Ok(found)
}

/// Plans one field's serialized name and skip state.
///
/// `named` is true for named struct fields and named variant fields; a
/// positional field has no output name, so `@rename` is rejected there.
@macro_helper
internal func plan_field(
  input: DeriveInput,
  member: MemberRef,
  base_name: *str,
  named: bool,
  rule: Option<RenameAll>,
) -> Result<NamePlan, Diagnostic> {
  let list = input.helpers(member);
  let mut skip = false;
  let mut skip_serializing = false;
  let mut renamed = false;
  let mut rename_text = String::new();
  let mut rename_span: usize = 0;
  let mut index: usize = 0;
  while index < list.len() {
    let attribute = list.at(index);
    let path = attribute.path().text();
    if path == "skip" {
      if skip {
        return Result::Err(Diagnostic::error(
          attribute.span(),
          "`@skip` appears more than once on this field",
        ));
      }
      skip = true;
      if !attribute.arguments().is_empty() {
        return Result::Err(Diagnostic::error(
          attribute.span(),
          "`@skip` takes no arguments",
        ));
      }
    } else if path == "skip_serializing" {
      if skip_serializing {
        return Result::Err(Diagnostic::error(
          attribute.span(),
          "`@skip_serializing` appears more than once on this field",
        ));
      }
      skip_serializing = true;
      if !attribute.arguments().is_empty() {
        return Result::Err(Diagnostic::error(
          attribute.span(),
          "`@skip_serializing` takes no arguments",
        ));
      }
    } else if path == "rename" {
      if renamed {
        return Result::Err(Diagnostic::error(
          attribute.span(),
          "`@rename` appears more than once on this field",
        ));
      }
      if !named {
        return Result::Err(Diagnostic::error(
          attribute.span(),
          "`@rename` applies to a named field or an enum variant, not to a positional field",
        ));
      }
      let arguments = attribute.arguments();
      if arguments.len() != 1 {
        return Result::Err(Diagnostic::error(
          attribute.span(),
          "`@rename` expects one non-empty string literal",
        ));
      }
      let value = decode_string_literal(arguments.at(0).text(), attribute.span())?;
      if value.is_empty() {
        return Result::Err(Diagnostic::error(
          attribute.span(),
          "`@rename` requires a non-empty name",
        ));
      }
      renamed = true;
      rename_text = value;
      rename_span = attribute.span();
    }
    index += 1;
  }
  let skipped = skip || skip_serializing;
  if renamed {
    return Result::Ok(NamePlan {
      text: rename_text,
      origin_span: rename_span,
      skipped: skipped,
    });
  }
  if named {
    match rule {
      Option::Some(info) => {
        let converted = convert_case(base_name, info.rule());
        if converted.is_empty() {
          return Result::Err(Diagnostic::error(
            info.span(),
            "`@rename_all` produced an empty serialized name",
          ));
        }
        return Result::Ok(NamePlan {
          text: converted,
          origin_span: info.span(),
          skipped: skipped,
        });
      }
      Option::None => {}
    }
  }
  let mut copied = String::new();
  copied.push_str(base_name);
  Result::Ok(NamePlan { text: copied, origin_span: 0, skipped: skipped })
}

/// Plans one enum variant's serialized name.
@macro_helper
internal func plan_variant(
  input: DeriveInput,
  member: MemberRef,
  variant: Node,
  rule: Option<RenameAll>,
) -> Result<NamePlan, Diagnostic> {
  let list = input.helpers(member);
  let mut renamed = false;
  let mut rename_text = String::new();
  let mut rename_span: usize = 0;
  let mut index: usize = 0;
  while index < list.len() {
    let attribute = list.at(index);
    let path = attribute.path().text();
    if path == "skip" {
      return Result::Err(Diagnostic::error(
        attribute.span(),
        "`@skip` applies to a field, not to an enum variant",
      ));
    }
    if path == "skip_serializing" {
      return Result::Err(Diagnostic::error(
        attribute.span(),
        "`@skip_serializing` applies to a field, not to an enum variant",
      ));
    }
    if path == "rename" {
      if renamed {
        return Result::Err(Diagnostic::error(
          attribute.span(),
          "`@rename` appears more than once on this variant",
        ));
      }
      let arguments = attribute.arguments();
      if arguments.len() != 1 {
        return Result::Err(Diagnostic::error(
          attribute.span(),
          "`@rename` expects one non-empty string literal",
        ));
      }
      let value = decode_string_literal(arguments.at(0).text(), attribute.span())?;
      if value.is_empty() {
        return Result::Err(Diagnostic::error(
          attribute.span(),
          "`@rename` requires a non-empty name",
        ));
      }
      renamed = true;
      rename_text = value;
      rename_span = attribute.span();
    }
    index += 1;
  }
  if renamed {
    return Result::Ok(NamePlan {
      text: rename_text,
      origin_span: rename_span,
      skipped: false,
    });
  }
  let base_name = variant.name().text();
  match rule {
    Option::Some(info) => {
      let converted = convert_case(base_name, info.rule());
      if converted.is_empty() {
        return Result::Err(Diagnostic::error(
          info.span(),
          "`@rename_all` produced an empty serialized name",
        ));
      }
      Result::Ok(NamePlan {
        text: converted,
        origin_span: info.span(),
        skipped: false,
      })
    }
    Option::None => {
      let mut copied = String::new();
      copied.push_str(base_name);
      Result::Ok(NamePlan { text: copied, origin_span: 0, skipped: false })
    }
  }
}

/// Decodes one string literal token into its text.
@macro_helper
internal func decode_string_literal(text: *str, span: usize) -> Result<String, Diagnostic> {
  let length = text.len();
  if length < 2 {
    return Result::Err(Diagnostic::error(
      span,
      "expected one string literal argument",
    ));
  }
  let first = match text.get_char(0) {
    Option::Some(value) => value,
    Option::None => {
      return Result::Err(Diagnostic::error(
        span,
        "expected one string literal argument",
      ));
    }
  };
  let last = match text.get_char(length - 1) {
    Option::Some(value) => value,
    Option::None => {
      return Result::Err(Diagnostic::error(
        span,
        "expected one string literal argument",
      ));
    }
  };
  if first != '"' || last != '"' {
    return Result::Err(Diagnostic::error(
      span,
      "expected one string literal argument",
    ));
  }
  let inner = match text.get(1, length - 1) {
    Option::Some(value) => value,
    Option::None => {
      return Result::Err(Diagnostic::error(
        span,
        "expected one string literal argument",
      ));
    }
  };
  let end = inner.len();
  let mut cursor: usize = 0;
  let mut result = String::new();
  while cursor < end {
    let character = match inner.get_char(cursor) {
      Option::Some(value) => value,
      Option::None => {
        return Result::Err(Diagnostic::error(span, "invalid string literal argument"));
      }
    };
    if character != '\\' {
      result.push(character);
      cursor += character.len_utf8();
      continue;
    }
    cursor += 1;
    let escape = match inner.get_char(cursor) {
      Option::Some(value) => value,
      Option::None => {
        return Result::Err(Diagnostic::error(
          span,
          "string literal argument ends with an incomplete escape",
        ));
      }
    };
    cursor += escape.len_utf8();
    match escape {
      '0' => result.push('\0'),
      't' => result.push('\t'),
      'n' => result.push('\n'),
      'r' => result.push('\r'),
      '"' => result.push('"'),
      '\'' => result.push('\''),
      '\\' => result.push('\\'),
      'x' => decode_hex_escape(inner, &mut cursor, &mut result, span)?,
      'u' => decode_unicode_escape(inner, &mut cursor, &mut result, span)?,
      '\n' => skip_continuation(inner, &mut cursor),
      '\r' => {
        let next = match inner.get_char(cursor) {
          Option::Some(value) => value,
          Option::None => {
            return Result::Err(Diagnostic::error(
              span,
              "line continuation must use a line feed or carriage-return/line-feed pair",
            ));
          }
        };
        if next != '\n' {
          return Result::Err(Diagnostic::error(
            span,
            "line continuation must use a line feed or carriage-return/line-feed pair",
          ));
        }
        cursor += 1;
        skip_continuation(inner, &mut cursor);
      }
      _ => {
        return Result::Err(Diagnostic::error(
          span,
          "unknown escape sequence in string literal argument",
        ));
      }
    }
  }
  Result::Ok(result)
}

/// Decodes `\xNN`, advancing `cursor` past the two digits.
@macro_helper
internal func decode_hex_escape(
  text: *str,
  cursor: *mut usize,
  result: *mut String,
  span: usize,
) -> Result<(), Diagnostic> {
  let first = match next_literal_char(text, cursor) {
    Option::Some(value) => value,
    Option::None => {
      return Result::Err(Diagnostic::error(
        span,
        "`\\x` escape needs exactly two hexadecimal digits",
      ));
    }
  };
  let second = match next_literal_char(text, cursor) {
    Option::Some(value) => value,
    Option::None => {
      return Result::Err(Diagnostic::error(
        span,
        "`\\x` escape needs exactly two hexadecimal digits",
      ));
    }
  };
  let high = match hex_digit_value(first) {
    Option::Some(value) => value,
    Option::None => {
      return Result::Err(Diagnostic::error(
        span,
        "`\\x` escape needs exactly two hexadecimal digits",
      ));
    }
  };
  let low = match hex_digit_value(second) {
    Option::Some(value) => value,
    Option::None => {
      return Result::Err(Diagnostic::error(
        span,
        "`\\x` escape needs exactly two hexadecimal digits",
      ));
    }
  };
  let value = high * 16 + low;
  if value > 0x7f {
    return Result::Err(Diagnostic::error(
      span,
      "`\\x` escape is outside the allowed range 0x00..=0x7F",
    ));
  }
  push_scalar(result, value, span)
}

/// Decodes `\u{...}`, advancing `cursor` past the closing brace.
@macro_helper
internal func decode_unicode_escape(
  text: *str,
  cursor: *mut usize,
  result: *mut String,
  span: usize,
) -> Result<(), Diagnostic> {
  let open = match next_literal_char(text, cursor) {
    Option::Some(value) => value,
    Option::None => {
      return Result::Err(Diagnostic::error(
        span,
        "Unicode escapes require braces",
      ));
    }
  };
  if open != '{' {
    return Result::Err(Diagnostic::error(
      span,
      "Unicode escapes require braces",
    ));
  }
  let mut value: u32 = 0;
  let mut digits: usize = 0;
  let mut closed = false;
  let mut cursor_value = *cursor;
  let end = text.len();
  while cursor_value < end {
    let character = match text.get_char(cursor_value) {
      Option::Some(value) => value,
      Option::None => {
        return Result::Err(Diagnostic::error(
          span,
          "Unicode escape is malformed",
        ));
      }
    };
    if character == '}' {
      cursor_value += 1;
      closed = true;
      break;
    }
    let digit = match hex_digit_value(character) {
      Option::Some(value) => value,
      Option::None => {
        return Result::Err(Diagnostic::error(
          span,
          "Unicode escape is malformed",
        ));
      }
    };
    if digits == 6 {
      return Result::Err(Diagnostic::error(
        span,
        "Unicode escape has more than six hexadecimal digits",
      ));
    }
    value = value * 16 + digit;
    digits += 1;
    cursor_value += character.len_utf8();
  }
  if !closed {
    return Result::Err(Diagnostic::error(
      span,
      "Unicode escape is not closed with `}`",
    ));
  }
  if digits == 0 {
    return Result::Err(Diagnostic::error(
      span,
      "Unicode escape needs at least one hexadecimal digit",
    ));
  }
  *cursor = cursor_value;
  push_scalar(result, value, span)
}

/// Returns the next character of `text` and advances `cursor`.
@macro_helper
internal func next_literal_char(text: *str, cursor: *mut usize) -> Option<char> {
  let current = *cursor;
  match text.get_char(current) {
    Option::Some(value) => {
      *cursor = current + value.len_utf8();
      Option::Some(value)
    }
    Option::None => Option::None,
  }
}

/// Skips the whitespace consumed by a string line continuation.
@macro_helper
internal func skip_continuation(text: *str, cursor: *mut usize) {
  let end = text.len();
  while *cursor < end {
    let character = match text.get_char(*cursor) {
      Option::Some(value) => value,
      Option::None => break,
    };
    if character == ' ' || character == '\t' || character == '\n' {
      *cursor += character.len_utf8();
      continue;
    }
    if character == '\r' {
      *cursor += 1;
      continue;
    }
    break;
  }
}

/// Returns the numeric value of an ASCII hexadecimal digit.
@macro_helper
internal func hex_digit_value(character: char) -> Option<u32> {
  let code = character.to_u32();
  if code >= 48 && code <= 57 {
    return Option::Some(code - 48);
  }
  if code >= 65 && code <= 70 {
    return Option::Some(code - 65 + 10);
  }
  if code >= 97 && code <= 102 {
    return Option::Some(code - 97 + 10);
  }
  Option::None
}

/// Appends `value` encoded as UTF-8 to `result`.
@macro_helper
internal func push_scalar(
  result: *mut String,
  value: u32,
  span: usize,
) -> Result<(), Diagnostic> {
  if value > 0x10ffff || (value >= 0xd800 && value <= 0xdfff) {
    return Result::Err(Diagnostic::error(
      span,
      "Unicode escape is not a valid Unicode scalar value",
    ));
  }
  let mut bytes: [u8; 4] = [0; 4];
  let count: usize;
  if value <= 0x7f {
    bytes[0] = value as u8;
    count = 1;
  } else if value <= 0x7ff {
    bytes[0] = (0xc0u32 | (value >> 6u32)) as u8;
    bytes[1] = (0x80u32 | (value & 0x3fu32)) as u8;
    count = 2;
  } else if value <= 0xffffu32 {
    bytes[0] = (0xe0u32 | (value >> 12u32)) as u8;
    bytes[1] = (0x80u32 | ((value >> 6u32) & 0x3fu32)) as u8;
    bytes[2] = (0x80u32 | (value & 0x3fu32)) as u8;
    count = 3;
  } else {
    bytes[0] = (0xf0u32 | (value >> 18u32)) as u8;
    bytes[1] = (0x80u32 | ((value >> 12u32) & 0x3fu32)) as u8;
    bytes[2] = (0x80u32 | ((value >> 6u32) & 0x3fu32)) as u8;
    bytes[3] = (0x80u32 | (value & 0x3fu32)) as u8;
    count = 4;
  }
  let view = match from_utf8_checked(&bytes[..count]) {
    Result::Ok(value) => value,
    Result::Err(_) => {
      return Result::Err(Diagnostic::error(
        span,
        "Unicode escape is not a valid Unicode scalar value",
      ));
    }
  };
  (*result).push_str(view);
  Result::Ok(())
}

/// Parses one of the eight supported `@rename_all` case names.
@macro_helper
internal func parse_rule(name: *str) -> Option<RenameRule> {
  if name == "lowercase" {
    return Option::Some(RenameRule::Lower);
  }
  if name == "UPPERCASE" {
    return Option::Some(RenameRule::Upper);
  }
  if name == "snake_case" {
    return Option::Some(RenameRule::Snake);
  }
  if name == "SCREAMING_SNAKE_CASE" {
    return Option::Some(RenameRule::ScreamingSnake);
  }
  if name == "camelCase" {
    return Option::Some(RenameRule::Camel);
  }
  if name == "PascalCase" {
    return Option::Some(RenameRule::Pascal);
  }
  if name == "kebab-case" {
    return Option::Some(RenameRule::Kebab);
  }
  if name == "SCREAMING-KEBAB-CASE" {
    return Option::Some(RenameRule::ScreamingKebab);
  }
  Option::None
}

/// Converts one declaration name using `rule`.
@macro_helper
internal func convert_case(text: *str, rule: RenameRule) -> String {
  match rule {
    RenameRule::Lower => return map_ascii_case(text, false),
    RenameRule::Upper => return map_ascii_case(text, true),
    _ => {}
  }
  let mut characters = Vec::<char>::new();
  let mut iterator = text.chars();
  while iterator.has_next() {
    characters.push(iterator.next());
  }
  let count = characters.len();
  let mut result = String::new();
  let mut started = false;
  let mut in_word = false;
  let mut word_index: usize = 0;
  let mut index: usize = 0;
  while index < count {
    let character = characters[index];
    if character == '_' || character == '-' {
      in_word = false;
      index += 1;
      continue;
    }
    let mut split = !in_word;
    if in_word && is_ascii_upper(character) {
      let previous = characters[index - 1];
      if !is_ascii_upper(previous) {
        split = true;
      } else if index + 1 < count && is_ascii_lower(characters[index + 1]) {
        split = true;
      }
    }
    if split {
      in_word = false;
    }
    let first_of_word = !in_word;
    if first_of_word {
      if started {
        match rule {
          RenameRule::Snake => result.push('_'),
          RenameRule::ScreamingSnake => result.push('_'),
          RenameRule::Kebab => result.push('-'),
          RenameRule::ScreamingKebab => result.push('-'),
          _ => {}
        }
      }
      in_word = true;
      started = true;
      word_index += 1;
    }
    let mapped = match rule {
      RenameRule::Snake => ascii_lower(character),
      RenameRule::ScreamingSnake => ascii_upper(character),
      RenameRule::Kebab => ascii_lower(character),
      RenameRule::ScreamingKebab => ascii_upper(character),
      RenameRule::Camel => {
        if first_of_word && word_index > 1 {
          ascii_upper(character)
        } else {
          ascii_lower(character)
        }
      }
      RenameRule::Pascal => {
        if first_of_word {
          ascii_upper(character)
        } else {
          ascii_lower(character)
        }
      }
      _ => character,
    };
    result.push(mapped);
    index += 1;
  }
  result
}

/// Maps ASCII letters in `text` and leaves every other scalar unchanged.
@macro_helper
internal func map_ascii_case(text: *str, upper: bool) -> String {
  let mut result = String::new();
  let mut iterator = text.chars();
  while iterator.has_next() {
    let character = iterator.next();
    if upper {
      result.push(ascii_upper(character));
    } else {
      result.push(ascii_lower(character));
    }
  }
  result
}

/// Returns whether `character` is an ASCII lowercase letter.
@macro_helper
internal func is_ascii_lower(character: char) -> bool {
  let code = character.to_u32();
  code >= 97 && code <= 122
}

/// Returns whether `character` is an ASCII uppercase letter.
@macro_helper
internal func is_ascii_upper(character: char) -> bool {
  let code = character.to_u32();
  code >= 65 && code <= 90
}

/// Maps one ASCII lowercase letter to uppercase, leaving other scalars alone.
@macro_helper
internal func ascii_upper(character: char) -> char {
  if is_ascii_lower(character) {
    return UPPER_LETTERS[(character.to_u32() - 97) as usize];
  }
  character
}

/// Maps one ASCII uppercase letter to lowercase, leaving other scalars alone.
@macro_helper
internal func ascii_lower(character: char) -> char {
  if is_ascii_upper(character) {
    return LOWER_LETTERS[(character.to_u32() - 65) as usize];
  }
  character
}
