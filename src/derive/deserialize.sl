//! The `Deserialize` derive: one `Deserialize` implementation from a declaration.
//!
//! Named struct fields are decoded by name in input order, so input order does
//! not affect the result. Duplicate, missing, and unknown fields use the
//! decoder's typed error constructors. Enum variants are matched by wire name
//! or alias and decoded with the framing that matches their declaration shape.
//! A union is refused because reading an inactive field is undefined.
//!
//! Helpers owned by this derive are `@rename_all("case")` on the declaration,
//! `@rename("name")` on a named field or variant, `@alias("name")` on a named
//! field or variant, `@skip`, `@skip_deserializing`, and `@default_value` on a
//! field, and `@deny_unknown_fields` on the declaration. Helpers owned by
//! another derive in the same group are ignored.

module derive::deserialize;

use std::supermacro::Decl;
use std::supermacro::DeriveInput;
use std::supermacro::Diagnostic;
use std::supermacro::Items;
use std::supermacro::MemberRef;
use std::supermacro::Node;
use std::supermacro::NodeList;
use std::supermacro::Outcome;
use std::supermacro::StreamList;
use std::supermacro::TokenStream;
use std::supermacro::fail;
use std::supermacro::quote::quote_empty;
use std::supermacro::quote::quote_repeat;
use std::supermacro::quote::quote_string;
use std::supermacro::quote::quote_text;
use std::option::Option;
use std::result::Result;
use std::string::String;
use std::vec::Vec;
use derive::common;
use derive::de_helpers;
use derive::helpers;

/// Derives `Deserialize` for a struct or an enum.
///
/// ```seal
/// @derive(Deserialize)
/// struct Point {
///   x: i32,
///   y: i32,
/// }
/// ```
///
/// Every type parameter receives a `root::de::Deserialize` bound and written
/// `where` predicates are preserved. Fields that use a default value also add
/// a `core::default::Default` predicate for their field type. A union or any
/// other target is refused at the derive span.
@supermacro(
  form = derive,
  helper(
    @rename_all,
    @deny_unknown_fields,
    rename,
    alias,
    skip,
    skip_deserializing,
    default_value,
  ),
  budget(steps = 100_000_000),
)
public func Deserialize(input: DeriveInput) -> Outcome<Items> {
  match input.decl() {
    Decl::Struct(_) => struct_impl(input, input.target()),
    Decl::Enum(_) => enum_impl(input, input.target()),
    Decl::Union(_) => fail(
      Diagnostic::error(
        input.derive_span(),
        "a union writes its own Deserialize: reading an inactive field is undefined",
      ),
    ),
    _ => fail(
      Diagnostic::error(
        input.derive_span(),
        "Deserialize derives on a struct or on an enum",
      ),
    ),
  }
}

/// Writes the implementation for a struct declaration.
@macro_helper
func struct_impl(input: DeriveInput, target: Node) -> Outcome<Items> {
  let item = match de_helpers::item_plan(input) {
    Result::Ok(value) => value,
    Result::Err(diagnostic) => return fail(diagnostic),
  };
  let shape = target.field_shape();
  if shape == 0 {
    return unit_struct_impl(input, target, item);
  }
  if shape == 1 {
    return tuple_struct_impl(input, target, item);
  }
  named_struct_impl(input, target, item)
}

/// Writes the implementation for a unit struct declaration.
@macro_helper
func unit_struct_impl(
  input: DeriveInput,
  target: Node,
  item: de_helpers::ItemPlan,
) -> Outcome<Items> {
  let _ = input;
  let _ = item;
  let mut body = StreamList::new();
  body.push(quote_text("decoder.decode_unit()?; std::result::Result::Ok("));
  body.push(target.name().to_stream());
  body.push(quote_text(" {})"));
  let defaults = Vec::<TokenStream>::new();
  deserialize_method(target, quote_repeat(body, quote_empty()), defaults)
}

/// Writes the implementation for a positional struct declaration.
@macro_helper
func tuple_struct_impl(
  input: DeriveInput,
  target: Node,
  item: de_helpers::ItemPlan,
) -> Outcome<Items> {
  let fields = target.fields();
  let mut defaults = Vec::<TokenStream>::new();
  let mut index: usize = 0;
  while index < fields.len() {
    let field = fields.at(index);
    let plan = match de_helpers::plan_field(
      input,
      MemberRef::Field(index),
      "",
      false,
      item.rule(),
    ) {
      Result::Ok(value) => value,
      Result::Err(diagnostic) => return fail(diagnostic),
    };
    if plan.needs_default() && is_type_parameter_type(target, field) {
      defaults.push(field.type_syntax().tokens());
    }
    index += 1;
  }
  let mut body = StreamList::new();
  body.push(quote_text("decoder.begin_seq()?;"));
  index = 0;
  while index < fields.len() {
    let field = fields.at(index);
    let plan = match de_helpers::plan_field(
      input,
      MemberRef::Field(index),
      "",
      false,
      item.rule(),
    ) {
      Result::Ok(value) => value,
      Result::Err(diagnostic) => return fail(diagnostic),
    };
    let value_name = local_name("__v", index);
    body.push(positional_field_value(
      field,
      plan,
      value_name.as_str(),
      "tuple struct has too few elements",
    ));
    index += 1;
  }
  body.push(quote_text("if decoder.seq_has_next()? { return std::result::Result::Err(decoder.error(ErrorKind::Syntax, \"tuple struct has too many elements\")); } decoder.end_seq()?; std::result::Result::Ok("));
  body.push(target.name().to_stream());
  body.push(quote_text("("));
  let mut values = StreamList::new();
  index = 0;
  while index < fields.len() {
    let value_name = local_name("__v", index);
    values.push(quote_text(value_name.as_str()));
    index += 1;
  }
  body.push(quote_repeat(values, quote_text(", ")));
  body.push(quote_text("))"));
  deserialize_method(target, quote_repeat(body, quote_empty()), defaults)
}

/// Writes the implementation for a named struct declaration.
@macro_helper
func named_struct_impl(
  input: DeriveInput,
  target: Node,
  item: de_helpers::ItemPlan,
) -> Outcome<Items> {
  let fields = target.fields();
  let deny = item.deny_unknown();
  let mut struct_name = String::new();
  struct_name.push_str(target.name().text());
  let mut registry = helpers::NameRegistry::new();
  let mut defaults = Vec::<TokenStream>::new();
  let mut count: usize = 0;
  let mut index: usize = 0;
  while index < fields.len() {
    let field = fields.at(index);
    let plan = match de_helpers::plan_field(
      input,
      MemberRef::Field(index),
      field.name().text(),
      true,
      item.rule(),
    ) {
      Result::Ok(value) => value,
      Result::Err(diagnostic) => return fail(diagnostic),
    };
    match registry.add(plan.name(), plan.name_span(), input.derive_span()) {
      Result::Ok(()) => {}
      Result::Err(diagnostic) => return fail(diagnostic),
    }
    let mut alias_index: usize = 0;
    while alias_index < plan.alias_count() {
      match registry.add(
        plan.alias_at(alias_index),
        plan.alias_span(alias_index),
        input.derive_span(),
      ) {
        Result::Ok(()) => {}
        Result::Err(diagnostic) => return fail(diagnostic),
      }
      alias_index += 1;
    }
    if !plan.skip() {
      count += 1;
    }
    if plan.needs_default() && is_type_parameter_type(target, field) {
      defaults.push(field.type_syntax().tokens());
    }
    index += 1;
  }
  let mut body = StreamList::new();
  body.push(quote_text("decoder.begin_struct("));
  body.push(quote_string(struct_name.as_str()));
  body.push(quote_text(", "));
  body.push(count.to_stream());
  body.push(quote_text(")?;"));
  match append_named_input(
    input,
    fields,
    0,
    item.rule(),
    deny,
    struct_name.as_str(),
    &mut body,
  ) {
    Result::Ok(()) => {}
    Result::Err(diagnostic) => return fail(diagnostic),
  }
  let mut entries = StreamList::new();
  index = 0;
  while index < fields.len() {
    let field = fields.at(index);
    let plan = match de_helpers::plan_field(
      input,
      MemberRef::Field(index),
      field.name().text(),
      true,
      item.rule(),
    ) {
      Result::Ok(value) => value,
      Result::Err(diagnostic) => return fail(diagnostic),
    };
    entries.push(field_constructor(field, plan, index, struct_name.as_str()));
    index += 1;
  }
  body.push(quote_text("std::result::Result::Ok("));
  body.push(target.name().to_stream());
  body.push(quote_text(" { "));
  body.push(quote_repeat(entries, quote_text(", ")));
  body.push(quote_text(" })"));
  deserialize_method(target, quote_repeat(body, quote_text(" ")), defaults)
}

/// Writes the implementation for an enum declaration.
@macro_helper
func enum_impl(input: DeriveInput, target: Node) -> Outcome<Items> {
  let item = match de_helpers::item_plan(input) {
    Result::Ok(value) => value,
    Result::Err(diagnostic) => return fail(diagnostic),
  };
  let rule = item.rule();
  let deny = item.deny_unknown();
  let none_rule: Option<helpers::RenameAll> = Option::None;
  let variants = target.variants();
  let mut enum_name = String::new();
  enum_name.push_str(target.name().text());
  let mut defaults = Vec::<TokenStream>::new();
  let mut variant_registry = helpers::NameRegistry::new();
  let mut field_index: usize = 0;
  let mut variant_index: usize = 0;
  while variant_index < variants.len() {
    let variant = variants.at(variant_index);
    let variant_plan = match de_helpers::plan_variant(
      input,
      MemberRef::Variant(variant_index),
      variant,
      rule,
    ) {
      Result::Ok(value) => value,
      Result::Err(diagnostic) => return fail(diagnostic),
    };
    match variant_registry.add(
      variant_plan.name(),
      variant_plan.origin_span(),
      input.derive_span(),
    ) {
      Result::Ok(()) => {}
      Result::Err(diagnostic) => return fail(diagnostic),
    }
    let mut alias_index: usize = 0;
    while alias_index < variant_plan.alias_count() {
      match variant_registry.add(
        variant_plan.alias_at(alias_index),
        variant_plan.alias_span(alias_index),
        input.derive_span(),
      ) {
        Result::Ok(()) => {}
        Result::Err(diagnostic) => return fail(diagnostic),
      }
      alias_index += 1;
    }
    let shape = variant.field_shape();
    let named = shape == 2;
    let fields = variant.fields();
    let mut field_registry = helpers::NameRegistry::new();
    let mut local_index: usize = 0;
    while local_index < fields.len() {
      let field = fields.at(local_index);
      let base_name = if named { field.name().text() } else { "" };
      let plan = match de_helpers::plan_field(
        input,
        MemberRef::Field(field_index),
        base_name,
        named,
        none_rule,
      ) {
        Result::Ok(value) => value,
        Result::Err(diagnostic) => return fail(diagnostic),
      };
      if named {
        match field_registry.add(
          plan.name(),
          plan.name_span(),
          input.derive_span(),
        ) {
          Result::Ok(()) => {}
          Result::Err(diagnostic) => return fail(diagnostic),
        }
        let mut field_alias: usize = 0;
        while field_alias < plan.alias_count() {
          match field_registry.add(
            plan.alias_at(field_alias),
            plan.alias_span(field_alias),
            input.derive_span(),
          ) {
            Result::Ok(()) => {}
            Result::Err(diagnostic) => return fail(diagnostic),
          }
          field_alias += 1;
        }
      }
      if plan.needs_default() && is_type_parameter_type(target, field) {
        defaults.push(field.type_syntax().tokens());
      }
      field_index += 1;
      local_index += 1;
    }
    variant_index += 1;
  }
  if variants.len() == 0 {
    let mut body = StreamList::new();
    body.push(quote_text("let __variant = decoder.begin_variant("));
    body.push(quote_string(enum_name.as_str()));
    body.push(quote_text(")?; std::result::Result::Err(decoder.unknown_variant("));
    body.push(quote_string(enum_name.as_str()));
    body.push(quote_text(", __variant.as_str()))"));
    return deserialize_method(target, quote_repeat(body, quote_empty()), defaults);
  }
  let mut arms = StreamList::new();
  field_index = 0;
  variant_index = 0;
  while variant_index < variants.len() {
    let variant = variants.at(variant_index);
    let variant_plan = match de_helpers::plan_variant(
      input,
      MemberRef::Variant(variant_index),
      variant,
      rule,
    ) {
      Result::Ok(value) => value,
      Result::Err(diagnostic) => return fail(diagnostic),
    };
    let shape = variant.field_shape();
    let fields = variant.fields();
    let mut arm = StreamList::new();
    arm.push(quote_text("if "));
    arm.push(variant_condition(variant_plan));
    arm.push(quote_text(" { "));
    let mut wire_count: usize = 0;
    let mut local_index: usize = 0;
    while local_index < fields.len() {
      let field = fields.at(local_index);
      let named = shape == 2;
      let base_name = if named { field.name().text() } else { "" };
      let plan = match de_helpers::plan_field(
        input,
        MemberRef::Field(field_index + local_index),
        base_name,
        named,
        none_rule,
      ) {
        Result::Ok(value) => value,
        Result::Err(diagnostic) => return fail(diagnostic),
      };
      if !plan.skip() {
        wire_count += 1;
      }
      local_index += 1;
    }
    let mut shape_text: *str = "root::ser::VariantShape::Unit";
    let mut shape_len: usize = 0;
    if shape == 1 {
      if fields.len() == 1 {
        if wire_count == 1 {
          shape_text = "root::ser::VariantShape::Newtype";
          shape_len = 1;
        } else {
          shape_text = "root::ser::VariantShape::Unit";
          shape_len = 0;
        }
      } else {
        shape_text = "root::ser::VariantShape::Tuple";
        shape_len = wire_count;
      }
    } else if shape == 2 {
      shape_text = "root::ser::VariantShape::Struct";
      shape_len = wire_count;
    }
    arm.push(quote_text("decoder.variant_shape("));
    arm.push(quote_text(shape_text));
    arm.push(quote_text(", "));
    arm.push(shape_len.to_stream());
    arm.push(quote_text(")?; "));
    if shape == 0 {
      arm.push(quote_text("decoder.end_variant()?; return std::result::Result::Ok("));
      arm.push(common::variant_path(target, variant));
      arm.push(quote_text(");"));
    } else if shape == 1 {
      if fields.len() == 1 {
        let field = fields.at(0);
        let plan = match de_helpers::plan_field(
          input,
          MemberRef::Field(field_index),
          "",
          false,
          none_rule,
        ) {
          Result::Ok(value) => value,
          Result::Err(diagnostic) => return fail(diagnostic),
        };
        if plan.skip() {
          arm.push(quote_text("decoder.end_variant()?; return std::result::Result::Ok("));
          arm.push(common::variant_path(target, variant));
          arm.push(quote_text("("));
          arm.push(field_default(field));
          arm.push(quote_text("));"));
        } else if plan.skip_deserializing() {
          arm.push(quote_text("decoder.skip_value()?; decoder.end_variant()?; return std::result::Result::Ok("));
          arm.push(common::variant_path(target, variant));
          arm.push(quote_text("("));
          arm.push(field_default(field));
          arm.push(quote_text("));"));
        } else {
          let value_name = local_name("__v", 0);
          arm.push(quote_text("let "));
          arm.push(quote_text(value_name.as_str()));
          arm.push(quote_text(" = "));
          arm.push(field_decode(field));
          arm.push(quote_text("; decoder.end_variant()?; return std::result::Result::Ok("));
          arm.push(common::variant_path(target, variant));
          arm.push(quote_text("("));
          arm.push(quote_text(value_name.as_str()));
          arm.push(quote_text("));"));
        }
      } else {
        local_index = 0;
        while local_index < fields.len() {
          let field = fields.at(local_index);
          let plan = match de_helpers::plan_field(
            input,
            MemberRef::Field(field_index + local_index),
            "",
            false,
            none_rule,
          ) {
            Result::Ok(value) => value,
            Result::Err(diagnostic) => return fail(diagnostic),
          };
          let value_name = local_name("__v", local_index);
          arm.push(positional_field_value(
            field,
            plan,
            value_name.as_str(),
            "tuple variant has too few elements",
          ));
          local_index += 1;
        }
        arm.push(quote_text("if decoder.seq_has_next()? { return std::result::Result::Err(decoder.error(ErrorKind::Syntax, \"tuple variant has too many elements\")); } decoder.end_seq()?; decoder.end_variant()?; std::result::Result::Ok("));
        arm.push(common::variant_path(target, variant));
        arm.push(quote_text("("));
        let mut values = StreamList::new();
        local_index = 0;
        while local_index < fields.len() {
          let value_name = local_name("__v", local_index);
          values.push(quote_text(value_name.as_str()));
          local_index += 1;
        }
        arm.push(quote_repeat(values, quote_text(", ")));
        arm.push(quote_text("))"));
      }
    } else {
      let mut variant_struct = String::new();
      variant_struct.push_str(target.name().text());
      variant_struct.push_str("::");
      variant_struct.push_str(variant.name().text());
      match append_named_input(
        input,
        fields,
        field_index,
        none_rule,
        deny,
        variant_struct.as_str(),
        &mut arm,
      ) {
        Result::Ok(()) => {}
        Result::Err(diagnostic) => return fail(diagnostic),
      }
      let mut entries = StreamList::new();
      local_index = 0;
      while local_index < fields.len() {
        let field = fields.at(local_index);
        let plan = match de_helpers::plan_field(
          input,
          MemberRef::Field(field_index + local_index),
          field.name().text(),
          true,
          none_rule,
        ) {
          Result::Ok(value) => value,
          Result::Err(diagnostic) => return fail(diagnostic),
        };
        entries.push(field_constructor(
          field,
          plan,
          local_index,
          variant_struct.as_str(),
        ));
        local_index += 1;
      }
      arm.push(quote_text("let __value = "));
      arm.push(common::variant_path(target, variant));
      arm.push(quote_text(" { "));
      arm.push(quote_repeat(entries, quote_text(", ")));
      arm.push(quote_text(" }; decoder.end_variant()?; return std::result::Result::Ok(__value);"));
    }
    arm.push(quote_text(" }"));
    arms.push(quote_repeat(arm, quote_empty()));
    field_index += fields.len();
    variant_index += 1;
  }
  let mut body = StreamList::new();
  body.push(quote_text("let __variant = decoder.begin_variant("));
  body.push(quote_string(enum_name.as_str()));
  body.push(quote_text(")?; "));
  body.push(quote_repeat(arms, quote_text(" else ")));
  body.push(quote_text(" else { return std::result::Result::Err(decoder.unknown_variant("));
  body.push(quote_string(enum_name.as_str()));
  body.push(quote_text(", __variant.as_str())); }"));
  deserialize_method(target, quote_repeat(body, quote_empty()), defaults)
}

/// Appends declarations and the field loop for a named input object.
@macro_helper
func append_named_input(
  input: DeriveInput,
  fields: NodeList,
  field_index_start: usize,
  rule: Option<helpers::RenameAll>,
  deny: bool,
  struct_name: *str,
  body: *mut StreamList,
) -> Result<(), Diagnostic> {
  let mut local_index: usize = 0;
  while local_index < fields.len() {
    let field = fields.at(local_index);
    let plan = match de_helpers::plan_field(
      input,
      MemberRef::Field(field_index_start + local_index),
      field.name().text(),
      true,
      rule,
    ) {
      Result::Ok(value) => value,
      Result::Err(diagnostic) => return Result::Err(diagnostic),
    };
    (*body).push(field_declaration(field, plan, local_index));
    local_index += 1;
  }
  (*body).push(quote_text("while decoder.struct_next_field()? { "));
  if fields.len() > 0 {
    (*body).push(quote_text("let __field = decoder.struct_field_name()?; let __name = __field.name(); "));
    let mut branches = StreamList::new();
    local_index = 0;
    while local_index < fields.len() {
      let field = fields.at(local_index);
      let plan = match de_helpers::plan_field(
        input,
        MemberRef::Field(field_index_start + local_index),
        field.name().text(),
        true,
        rule,
      ) {
        Result::Ok(value) => value,
        Result::Err(diagnostic) => return Result::Err(diagnostic),
      };
      branches.push(field_branch(local_index, field, plan, struct_name));
      local_index += 1;
    }
    (*body).push(quote_repeat(branches, quote_text(" else ")));
    (*body).push(quote_text(" else { "));
    append_unknown_field(body, deny, struct_name);
    (*body).push(quote_text(" } "));
  } else if deny {
    (*body).push(quote_text("let __field = decoder.struct_field_name()?; return std::result::Result::Err(decoder.unknown_field("));
    (*body).push(quote_string(struct_name));
    (*body).push(quote_text(", &__field));"));
  } else {
    (*body).push(quote_text("let _ = decoder.struct_field_name()?; decoder.skip_value()?;"));
  }
  (*body).push(quote_text(" } decoder.end_struct()?;"));
  Result::Ok(())
}

/// Appends the unknown-field behavior.
@macro_helper
func append_unknown_field(body: *mut StreamList, deny: bool, struct_name: *str) {
  if deny {
    (*body).push(quote_text("return std::result::Result::Err(decoder.unknown_field("));
    (*body).push(quote_string(struct_name));
    (*body).push(quote_text(", &__field));"));
  } else {
    (*body).push(quote_text("decoder.skip_value()?;"));
  }
}

/// Returns the declaration of one named field's decoder state.
@macro_helper
func field_declaration(
  field: Node,
  plan: de_helpers::FieldPlan,
  index: usize,
) -> TokenStream {
  let mut parts = StreamList::new();
  if plan.omitted_input() {
    let seen = local_name("__seen", index);
    parts.push(quote_text("let mut "));
    parts.push(quote_text(seen.as_str()));
    parts.push(quote_text(": bool = false;"));
  } else {
    let storage = local_name("__d", index);
    parts.push(quote_text("let mut "));
    parts.push(quote_text(storage.as_str()));
    parts.push(quote_text(": std::option::Option<"));
    parts.push(field.type_syntax().tokens());
    parts.push(quote_text("> = std::option::Option::None;"));
  }
  quote_repeat(parts, quote_empty())
}

/// Returns one `if` branch that matches a named field by canonical name or alias.
@macro_helper
func field_branch(
  index: usize,
  field: Node,
  plan: de_helpers::FieldPlan,
  struct_name: *str,
) -> TokenStream {
  let mut branch = StreamList::new();
  branch.push(quote_text("if __name == "));
  branch.push(quote_string(plan.name()));
  let mut alias_index: usize = 0;
  while alias_index < plan.alias_count() {
    branch.push(quote_text(" || __name == "));
    branch.push(quote_string(plan.alias_at(alias_index)));
    alias_index += 1;
  }
  branch.push(quote_text(" { "));
  if plan.omitted_input() {
    let seen = local_name("__seen", index);
    branch.push(quote_text("if "));
    branch.push(quote_text(seen.as_str()));
    branch.push(quote_text(" { return std::result::Result::Err(decoder.duplicate_field("));
    branch.push(quote_string(struct_name));
    branch.push(quote_text(", "));
    branch.push(quote_string(plan.name()));
    branch.push(quote_text(")); } "));
    branch.push(quote_text(seen.as_str()));
    branch.push(quote_text(" = true; decoder.skip_value()?;"));
  } else {
    let storage = local_name("__d", index);
    branch.push(quote_text("if "));
    branch.push(quote_text(storage.as_str()));
    branch.push(quote_text(".is_some() { return std::result::Result::Err(decoder.duplicate_field("));
    branch.push(quote_string(struct_name));
    branch.push(quote_text(", "));
    branch.push(quote_string(plan.name()));
    branch.push(quote_text(")); } "));
    branch.push(quote_text(storage.as_str()));
    branch.push(quote_text(" = std::option::Option::Some("));
    branch.push(field_decode(field));
    branch.push(quote_text(");"));
  }
  branch.push(quote_text(" }"));
  quote_repeat(branch, quote_empty())
}

/// Returns one named field initializer for the constructed value.
@macro_helper
func field_constructor(
  field: Node,
  plan: de_helpers::FieldPlan,
  index: usize,
  struct_name: *str,
) -> TokenStream {
  let mut entry = StreamList::new();
  entry.push(field.name().to_stream());
  entry.push(quote_text(": "));
  if plan.omitted_input() {
    entry.push(field_default(field));
  } else {
    let storage = local_name("__d", index);
    entry.push(quote_text("match "));
    entry.push(quote_text(storage.as_str()));
    entry.push(quote_text(" { std::option::Option::Some(value) => value, std::option::Option::None => "));
    if plan.default_value() {
      entry.push(field_default(field));
    } else {
      entry.push(quote_text("return std::result::Result::Err(decoder.missing_field("));
      entry.push(quote_string(struct_name));
      entry.push(quote_text(", "));
      entry.push(quote_string(plan.name()));
      entry.push(quote_text("))"));
    }
    entry.push(quote_text(" }"));
  }
  quote_repeat(entry, quote_empty())
}

/// Returns one positional field's sequence read and binding.
@macro_helper
func positional_field_value(
  field: Node,
  plan: de_helpers::FieldPlan,
  value_name: *str,
  too_few: *str,
) -> TokenStream {
  let mut parts = StreamList::new();
  if plan.skip() {
    parts.push(quote_text("let "));
    parts.push(quote_text(value_name));
    parts.push(quote_text(" = "));
    parts.push(field_default(field));
    parts.push(quote_text("; "));
  } else if plan.skip_deserializing() {
    parts.push(quote_text("if !decoder.seq_has_next()? { return std::result::Result::Err(decoder.error(ErrorKind::Syntax, "));
    parts.push(quote_string(too_few));
    parts.push(quote_text(")); } decoder.skip_value()?; let "));
    parts.push(quote_text(value_name));
    parts.push(quote_text(" = "));
    parts.push(field_default(field));
    parts.push(quote_text("; "));
  } else if plan.default_value() {
    parts.push(quote_text("let "));
    parts.push(quote_text(value_name));
    parts.push(quote_text(" = if decoder.seq_has_next()? { "));
    parts.push(field_decode(field));
    parts.push(quote_text(" } else { "));
    parts.push(field_default(field));
    parts.push(quote_text(" }; "));
  } else {
    parts.push(quote_text("if !decoder.seq_has_next()? { return std::result::Result::Err(decoder.error(ErrorKind::Syntax, "));
    parts.push(quote_string(too_few));
    parts.push(quote_text(")); } let "));
    parts.push(quote_text(value_name));
    parts.push(quote_text(" = "));
    parts.push(field_decode(field));
    parts.push(quote_text("; "));
  }
  quote_repeat(parts, quote_empty())
}

/// Returns the condition that matches a variant by canonical name or alias.
@macro_helper
func variant_condition(plan: de_helpers::VariantPlan) -> TokenStream {
  let mut parts = StreamList::new();
  parts.push(quote_text("__variant.as_str() == "));
  parts.push(quote_string(plan.name()));
  let mut alias_index: usize = 0;
  while alias_index < plan.alias_count() {
    parts.push(quote_text(" || __variant.as_str() == "));
    parts.push(quote_string(plan.alias_at(alias_index)));
    alias_index += 1;
  }
  quote_repeat(parts, quote_empty())
}

/// Builds the derived `deserialize` method and wraps it in its `impl`.
@macro_helper
func deserialize_method(
  target: Node,
  body: TokenStream,
  defaults: Vec<TokenStream>,
) -> Outcome<Items> {
  let type_parameter = common::method_type_parameter(target, "SealDecoder");
  let mut signature = StreamList::new();
  signature.push(quote_text("deserialize<"));
  signature.push(quote_text(type_parameter.as_str()));
  signature.push(quote_text(": root::de::Decoder>(decoder: *mut "));
  signature.push(quote_text(type_parameter.as_str()));
  signature.push(quote_text(") -> std::result::Result<"));
  signature.push(common::self_type(target));
  signature.push(quote_text(", root::error::Error>"));
  let method = common::method(quote_repeat(signature, quote_empty()), body);
  common::finish(
    common::impl_prefix_with_defaults(target, "root::de::Deserialize", defaults),
    method,
    target.name().span(),
  )
}

/// Returns `<FieldTy as root::de::Deserialize>::deserialize(decoder)?`.
@macro_helper
func field_decode(field: Node) -> TokenStream {
  let mut parts = StreamList::new();
  parts.push(quote_text("<"));
  parts.push(field.type_syntax().tokens());
  parts.push(quote_text(" as root::de::Deserialize>::deserialize(decoder)?"));
  quote_repeat(parts, quote_empty())
}

/// Returns `core::default::default_of::<FieldTy>()`.
@macro_helper
func field_default(field: Node) -> TokenStream {
  let mut parts = StreamList::new();
  parts.push(quote_text("core::default::default_of::<"));
  parts.push(field.type_syntax().tokens());
  parts.push(quote_text(">()"));
  quote_repeat(parts, quote_empty())
}

/// Returns whether a field type is exactly one type parameter of `target`.
///
/// Seal accepts `where` predicates only on type parameters, so a default
/// predicate is written only for a type-parameter field type. Concrete field
/// types rely on the obligation at the generated default call.
@macro_helper
func is_type_parameter_type(target: Node, field: Node) -> bool {
  let tokens = field.type_syntax().tokens();
  if tokens.len() != 1 {
    return false;
  }
  let text = tokens.at(0).text();
  let params = target.generics();
  let mut index: usize = 0;
  while index < params.len() {
    let param = params.at(index);
    if common::is_type_parameter(param) && param.name().text() == text {
      return true;
    }
    index += 1;
  }
  false
}

/// Returns a generated temporary name `prefix` followed by `index`.
@macro_helper
func local_name(prefix: *str, index: usize) -> String {
  let mut name = String::new();
  name.push_str(prefix);
  let number = common::number_text(index);
  name.push_str(number.as_str());
  name
}
