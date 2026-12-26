//! Helper parsing for the `Deserialize` derive.
//!
//! The `Deserialize` derive owns deserialization-only helpers and shares the
//! naming helpers with `Serialize`. It reads only helpers it owns (except for
//! shared helpers it also owns) and ignores helpers owned by other derives in
//! the same derive group. Every helper failure points at the helper's own
//! span.

module derive::de_helpers;

use std::supermacro::DeriveInput;
use std::supermacro::Diagnostic;
use std::supermacro::MemberRef;
use std::supermacro::Node;
use std::option::Option;
use std::result::Result;
use std::string::String;
use std::vec::Vec;
use derive::helpers;

/// Item-level helpers read by the `Deserialize` derive.
internal struct ItemPlan {
  rule: Option<helpers::RenameAll>,
  deny_unknown: bool,
}

impl ItemPlan {
  /// Returns the `@rename_all` rule, if present.
  internal func rule(self: *ItemPlan) -> Option<helpers::RenameAll> {
    (*self).rule
  }

  /// Returns whether unknown named fields are rejected.
  internal func deny_unknown(self: *ItemPlan) -> bool {
    (*self).deny_unknown
  }
}

/// Parses item-level helpers for the `Deserialize` derive.
@macro_helper
internal func item_plan(input: DeriveInput) -> Result<ItemPlan, Diagnostic> {
  let rule = match helpers::item_rename_all(input) {
    Result::Ok(value) => value,
    Result::Err(diagnostic) => return Result::Err(diagnostic),
  };
  let list = input.helpers(MemberRef::Item());
  let mut deny_unknown = false;
  let mut index: usize = 0;
  while index < list.len() {
    let attribute = list.at(index);
    let path = attribute.path().text();
    if path == "deny_unknown_fields" {
      if deny_unknown {
        return Result::Err(Diagnostic::error(
          attribute.span(),
          "`@deny_unknown_fields` appears more than once on this declaration",
        ));
      }
      if !attribute.arguments().is_empty() {
        return Result::Err(Diagnostic::error(
          attribute.span(),
          "`@deny_unknown_fields` takes no arguments",
        ));
      }
      deny_unknown = true;
    } else if path == "alias" {
      return Result::Err(Diagnostic::error(
        attribute.span(),
        "`@alias` applies to a named field or an enum variant, not to a declaration",
      ));
    } else if path == "default_value" {
      return Result::Err(Diagnostic::error(
        attribute.span(),
        "`@default_value` applies to a field, not to a declaration",
      ));
    } else if path == "skip" {
      return Result::Err(Diagnostic::error(
        attribute.span(),
        "`@skip` applies to a field, not to a declaration",
      ));
    } else if path == "skip_deserializing" {
      return Result::Err(Diagnostic::error(
        attribute.span(),
        "`@skip_deserializing` applies to a field, not to a declaration",
      ));
    } else if path == "rename" {
      return Result::Err(Diagnostic::error(
        attribute.span(),
        "`@rename` applies to a named field or an enum variant, not to a declaration",
      ));
    }
    index += 1;
  }
  Result::Ok(ItemPlan { rule: rule, deny_unknown: deny_unknown })
}

/// One field's deserialization contract.
internal struct FieldPlan {
  text: String,
  name_span: usize,
  aliases: Vec<String>,
  alias_spans: Vec<usize>,
  skip: bool,
  skip_deserializing: bool,
  default_value: bool,
}

impl FieldPlan {
  /// Returns the canonical input name.
  @macro_helper
  internal func name(self: *FieldPlan) -> *str {
    (*self).text.as_str()
  }

  /// Returns the helper span that decided the canonical name, or `0`.
  internal func name_span(self: *FieldPlan) -> usize {
    (*self).name_span
  }

  /// Returns the number of aliases.
  internal func alias_count(self: *FieldPlan) -> usize {
    (*self).aliases.len()
  }

  /// Returns an alias name by index.
  @macro_helper
  internal func alias_at(self: *FieldPlan, index: usize) -> *str {
    (*self).aliases[index].as_str()
  }

  /// Returns an alias helper span by index.
  internal func alias_span(self: *FieldPlan, index: usize) -> usize {
    (*self).alias_spans[index]
  }

  /// Returns whether `@skip` removes the field from both formats.
  internal func skip(self: *FieldPlan) -> bool {
    (*self).skip
  }

  /// Returns whether `@skip_deserializing` skips the field value on input.
  internal func skip_deserializing(self: *FieldPlan) -> bool {
    (*self).skip_deserializing
  }

  /// Returns whether a missing field uses its default value.
  internal func default_value(self: *FieldPlan) -> bool {
    (*self).default_value
  }

  /// Returns whether input recognizes the field name but does not decode it.
  internal func omitted_input(self: *FieldPlan) -> bool {
    (*self).skip || (*self).skip_deserializing
  }

  /// Returns whether the implementation needs `FieldTy: Default`.
  internal func needs_default(self: *FieldPlan) -> bool {
    (*self).skip || (*self).skip_deserializing || (*self).default_value
  }
}

/// Parses field-level helpers for the `Deserialize` derive.
///
/// `named` is true for named struct fields and named variant fields. A
/// positional field has no input name, so name helpers are rejected there.
@macro_helper
internal func plan_field(
  input: DeriveInput,
  member: MemberRef,
  base_name: *str,
  named: bool,
  rule: Option<helpers::RenameAll>,
) -> Result<FieldPlan, Diagnostic> {
  let list = input.helpers(member);
  let mut skip = false;
  let mut skip_deserializing = false;
  let mut default_value = false;
  let mut renamed = false;
  let mut rename_text = String::new();
  let mut rename_span: usize = 0;
  let mut aliases = Vec::<String>::new();
  let mut alias_spans = Vec::<usize>::new();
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
      if !attribute.arguments().is_empty() {
        return Result::Err(Diagnostic::error(
          attribute.span(),
          "`@skip` takes no arguments",
        ));
      }
      skip = true;
    } else if path == "skip_deserializing" {
      if skip_deserializing {
        return Result::Err(Diagnostic::error(
          attribute.span(),
          "`@skip_deserializing` appears more than once on this field",
        ));
      }
      if !attribute.arguments().is_empty() {
        return Result::Err(Diagnostic::error(
          attribute.span(),
          "`@skip_deserializing` takes no arguments",
        ));
      }
      skip_deserializing = true;
    } else if path == "default_value" {
      if default_value {
        return Result::Err(Diagnostic::error(
          attribute.span(),
          "`@default_value` appears more than once on this field",
        ));
      }
      if !attribute.arguments().is_empty() {
        return Result::Err(Diagnostic::error(
          attribute.span(),
          "`@default_value` takes no arguments",
        ));
      }
      default_value = true;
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
      let value = match helpers::decode_string_literal(
        arguments.at(0).text(),
        attribute.span(),
      ) {
        Result::Ok(text) => text,
        Result::Err(diagnostic) => return Result::Err(diagnostic),
      };
      if value.is_empty() {
        return Result::Err(Diagnostic::error(
          attribute.span(),
          "`@rename` requires a non-empty name",
        ));
      }
      renamed = true;
      rename_text = value;
      rename_span = attribute.span();
    } else if path == "alias" {
      if !named {
        return Result::Err(Diagnostic::error(
          attribute.span(),
          "`@alias` applies to a named field or an enum variant, not to a positional field",
        ));
      }
      let arguments = attribute.arguments();
      if arguments.len() != 1 {
        return Result::Err(Diagnostic::error(
          attribute.span(),
          "`@alias` expects one non-empty string literal",
        ));
      }
      let value = match helpers::decode_string_literal(
        arguments.at(0).text(),
        attribute.span(),
      ) {
        Result::Ok(text) => text,
        Result::Err(diagnostic) => return Result::Err(diagnostic),
      };
      if value.is_empty() {
        return Result::Err(Diagnostic::error(
          attribute.span(),
          "`@alias` requires a non-empty name",
        ));
      }
      aliases.push(value);
      alias_spans.push(attribute.span());
    } else if path == "rename_all" {
      return Result::Err(Diagnostic::error(
        attribute.span(),
        "`@rename_all` applies to a declaration, not to a field",
      ));
    } else if path == "deny_unknown_fields" {
      return Result::Err(Diagnostic::error(
        attribute.span(),
        "`@deny_unknown_fields` applies to a declaration, not to a field",
      ));
    }
    index += 1;
  }
  let mut text = String::new();
  if renamed {
    text = rename_text;
  } else if named {
    match rule {
      Option::Some(info) => {
        let converted = helpers::convert_case(base_name, info.rule());
        if converted.is_empty() {
          return Result::Err(Diagnostic::error(
            info.span(),
            "`@rename_all` produced an empty serialized name",
          ));
        }
        text = converted;
        rename_span = info.span();
      }
      Option::None => {
        text.push_str(base_name);
      }
    }
  } else {
    text.push_str(base_name);
  }
  Result::Ok(FieldPlan {
    text: text,
    name_span: rename_span,
    aliases: aliases,
    alias_spans: alias_spans,
    skip: skip,
    skip_deserializing: skip_deserializing,
    default_value: default_value,
  })
}

/// One enum variant's deserialization contract.
internal struct VariantPlan {
  text: String,
  origin_span: usize,
  aliases: Vec<String>,
  alias_spans: Vec<usize>,
}

impl VariantPlan {
  /// Returns the canonical input name.
  @macro_helper
  internal func name(self: *VariantPlan) -> *str {
    (*self).text.as_str()
  }

  /// Returns the helper span that decided the canonical name, or `0`.
  internal func origin_span(self: *VariantPlan) -> usize {
    (*self).origin_span
  }

  /// Returns the number of aliases.
  internal func alias_count(self: *VariantPlan) -> usize {
    (*self).aliases.len()
  }

  /// Returns an alias name by index.
  @macro_helper
  internal func alias_at(self: *VariantPlan, index: usize) -> *str {
    (*self).aliases[index].as_str()
  }

  /// Returns an alias helper span by index.
  internal func alias_span(self: *VariantPlan, index: usize) -> usize {
    (*self).alias_spans[index]
  }
}

/// Parses variant-level helpers for the `Deserialize` derive.
@macro_helper
internal func plan_variant(
  input: DeriveInput,
  member: MemberRef,
  variant: Node,
  rule: Option<helpers::RenameAll>,
) -> Result<VariantPlan, Diagnostic> {
  let list = input.helpers(member);
  let mut renamed = false;
  let mut rename_text = String::new();
  let mut rename_span: usize = 0;
  let mut aliases = Vec::<String>::new();
  let mut alias_spans = Vec::<usize>::new();
  let mut index: usize = 0;
  while index < list.len() {
    let attribute = list.at(index);
    let path = attribute.path().text();
    if path == "skip" {
      return Result::Err(Diagnostic::error(
        attribute.span(),
        "`@skip` applies to a field, not to an enum variant",
      ));
    } else if path == "skip_deserializing" {
      return Result::Err(Diagnostic::error(
        attribute.span(),
        "`@skip_deserializing` applies to a field, not to an enum variant",
      ));
    } else if path == "default_value" {
      return Result::Err(Diagnostic::error(
        attribute.span(),
        "`@default_value` applies to a field, not to an enum variant",
      ));
    } else if path == "rename_all" {
      return Result::Err(Diagnostic::error(
        attribute.span(),
        "`@rename_all` applies to a declaration, not to an enum variant",
      ));
    } else if path == "deny_unknown_fields" {
      return Result::Err(Diagnostic::error(
        attribute.span(),
        "`@deny_unknown_fields` applies to a declaration, not to an enum variant",
      ));
    } else if path == "rename" {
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
      let value = match helpers::decode_string_literal(
        arguments.at(0).text(),
        attribute.span(),
      ) {
        Result::Ok(text) => text,
        Result::Err(diagnostic) => return Result::Err(diagnostic),
      };
      if value.is_empty() {
        return Result::Err(Diagnostic::error(
          attribute.span(),
          "`@rename` requires a non-empty name",
        ));
      }
      renamed = true;
      rename_text = value;
      rename_span = attribute.span();
    } else if path == "alias" {
      let arguments = attribute.arguments();
      if arguments.len() != 1 {
        return Result::Err(Diagnostic::error(
          attribute.span(),
          "`@alias` expects one non-empty string literal",
        ));
      }
      let value = match helpers::decode_string_literal(
        arguments.at(0).text(),
        attribute.span(),
      ) {
        Result::Ok(text) => text,
        Result::Err(diagnostic) => return Result::Err(diagnostic),
      };
      if value.is_empty() {
        return Result::Err(Diagnostic::error(
          attribute.span(),
          "`@alias` requires a non-empty name",
        ));
      }
      aliases.push(value);
      alias_spans.push(attribute.span());
    }
    index += 1;
  }
  let mut text = String::new();
  if renamed {
    text = rename_text;
  } else {
    let base_name = variant.name().text();
    match rule {
      Option::Some(info) => {
        let converted = helpers::convert_case(base_name, info.rule());
        if converted.is_empty() {
          return Result::Err(Diagnostic::error(
            info.span(),
            "`@rename_all` produced an empty serialized name",
          ));
        }
        text = converted;
        rename_span = info.span();
      }
      Option::None => {
        text.push_str(base_name);
      }
    }
  }
  Result::Ok(VariantPlan {
    text: text,
    origin_span: rename_span,
    aliases: aliases,
    alias_spans: alias_spans,
  })
}
