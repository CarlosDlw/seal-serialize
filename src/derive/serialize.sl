//! The `Serialize` derive: one `Serialize` implementation from a declaration.
//!
//! Named struct fields encode in declaration order. Enum variants encode with
//! external tagging and the frame that matches their declaration shape. A union
//! is refused because only one field is active and reading any other field is
//! undefined.
//!
//! Helpers owned by this derive are `@rename_all("case")` on the declaration,
//! `@rename("name")` on a named field or variant, and `@skip` or
//! `@skip_serializing` on a field. Helpers owned by another derive in the same
//! group are ignored.

module derive::serialize;

use std::supermacro::Decl;
use std::supermacro::DeriveInput;
use std::supermacro::Diagnostic;
use std::supermacro::Items;
use std::supermacro::MemberRef;
use std::supermacro::Node;
use std::supermacro::Outcome;
use std::supermacro::StreamList;
use std::supermacro::TokenStream;
use std::supermacro::fail;
use std::supermacro::quote::quote_empty;
use std::supermacro::quote::quote_join;
use std::supermacro::quote::quote_repeat;
use std::supermacro::quote::quote_string;
use std::supermacro::quote::quote_text;
use std::option::Option;
use std::result::Result;
use derive::common;
use derive::helpers;

/// Derives `Serialize` for a struct or an enum.
///
/// ```seal
/// @derive(Serialize)
/// struct Point {
///   x: i32,
///   y: i32,
/// }
/// ```
///
/// Every type parameter receives a `root::ser::Serialize` bound and written
/// `where` predicates are preserved. A union or any other target is refused at
/// the derive span.
@supermacro(
  form = derive,
  helper(@rename_all, rename, skip, skip_serializing),
  budget(steps = 90_000_000),
)
public func Serialize(input: DeriveInput) -> Outcome<Items> {
  match input.decl() {
    Decl::Struct(_) => struct_impl(input, input.target()),
    Decl::Enum(_) => enum_impl(input, input.target()),
    Decl::Union(_) => fail(
      Diagnostic::error(
        input.derive_span(),
        "a union writes its own Serialize: reading an inactive field is undefined",
      ),
    ),
    _ => fail(
      Diagnostic::error(
        input.derive_span(),
        "Serialize derives on a struct or on an enum",
      ),
    ),
  }
}

/// Writes the implementation for a struct declaration.
@macro_helper
func struct_impl(input: DeriveInput, target: Node) -> Outcome<Items> {
  let rule = match helpers::item_rename_all(input) {
    Result::Ok(value) => value,
    Result::Err(diagnostic) => return fail(diagnostic),
  };
  let shape = target.field_shape();
  if shape == 0 {
    return unit_struct_impl(target);
  }
  if shape == 1 {
    return tuple_struct_impl(input, target, rule);
  }
  named_struct_impl(input, target, rule)
}

/// Writes the implementation for a unit struct declaration.
@macro_helper
func unit_struct_impl(target: Node) -> Outcome<Items> {
  let body = quote_text("let _ = self; serializer.serialize_unit()");
  serialize_method(target, body)
}

/// Writes the implementation for a positional struct declaration.
@macro_helper
func tuple_struct_impl(
  input: DeriveInput,
  target: Node,
  rule: Option<helpers::RenameAll>,
) -> Outcome<Items> {
  let _ = rule;
  let fields = target.fields();
  let none_rule: Option<helpers::RenameAll> = Option::None;
  let mut emitted: usize = 0;
  let mut index: usize = 0;
  while index < fields.len() {
    let plan = match helpers::plan_field(
      input,
      MemberRef::Field(index),
      "",
      false,
      none_rule,
    ) {
      Result::Ok(value) => value,
      Result::Err(diagnostic) => return fail(diagnostic),
    };
    if !plan.skipped() {
      emitted += 1;
    }
    index += 1;
  }
  let mut body = StreamList::new();
  body.push(quote_text("let _ = self; serializer.serialize_seq(std::option::Option::Some("));
  body.push(emitted.to_stream());
  body.push(quote_text("))?;"));
  index = 0;
  while index < fields.len() {
    let field = fields.at(index);
    let plan = match helpers::plan_field(
      input,
      MemberRef::Field(index),
      "",
      false,
      none_rule,
    ) {
      Result::Ok(value) => value,
      Result::Err(diagnostic) => return fail(diagnostic),
    };
    if !plan.skipped() {
      body.push(serialize_field(field, tuple_value(index)));
    }
    index += 1;
  }
  body.push(quote_text("serializer.serialize_seq_end()"));
  serialize_method(target, quote_repeat(body, quote_text(" ")))
}

/// Writes the implementation for a named struct declaration.
@macro_helper
func named_struct_impl(
  input: DeriveInput,
  target: Node,
  rule: Option<helpers::RenameAll>,
) -> Outcome<Items> {
  let fields = target.fields();
  let mut registry = helpers::NameRegistry::new();
  let mut emitted: usize = 0;
  let mut index: usize = 0;
  while index < fields.len() {
    let field = fields.at(index);
    let plan = match helpers::plan_field(
      input,
      MemberRef::Field(index),
      field.name().text(),
      true,
      rule,
    ) {
      Result::Ok(value) => value,
      Result::Err(diagnostic) => return fail(diagnostic),
    };
    if !plan.skipped() {
      match registry.add(plan.name(), plan.origin_span(), input.derive_span()) {
        Result::Ok(()) => {}
        Result::Err(diagnostic) => return fail(diagnostic),
      }
      emitted += 1;
    }
    index += 1;
  }
  let mut body = StreamList::new();
  body.push(quote_text("let _ = self; serializer.serialize_struct("));
  body.push(quote_string(target.name().text()));
  body.push(quote_text(", "));
  body.push(emitted.to_stream());
  body.push(quote_text(")?;"));
  index = 0;
  while index < fields.len() {
    let field = fields.at(index);
    let plan = match helpers::plan_field(
      input,
      MemberRef::Field(index),
      field.name().text(),
      true,
      rule,
    ) {
      Result::Ok(value) => value,
      Result::Err(diagnostic) => return fail(diagnostic),
    };
    if !plan.skipped() {
      let mut field_prefix = StreamList::new();
      field_prefix.push(quote_text("serializer.serialize_struct_field("));
      field_prefix.push(quote_string(plan.name()));
      field_prefix.push(quote_text(")?;"));
      body.push(quote_repeat(field_prefix, quote_empty()));
      body.push(serialize_field(field, named_value(field)));
    }
    index += 1;
  }
  body.push(quote_text("serializer.serialize_struct_end()"));
  serialize_method(target, quote_repeat(body, quote_text(" ")))
}

/// Writes the implementation for an enum declaration.
@macro_helper
func enum_impl(input: DeriveInput, target: Node) -> Outcome<Items> {
  let rule = match helpers::item_rename_all(input) {
    Result::Ok(value) => value,
    Result::Err(diagnostic) => return fail(diagnostic),
  };
  let variants = target.variants();
  let none_rule: Option<helpers::RenameAll> = Option::None;
  let mut variant_registry = helpers::NameRegistry::new();
  let mut variant_index: usize = 0;
  let mut field_index: usize = 0;
  while variant_index < variants.len() {
    let variant = variants.at(variant_index);
    let variant_plan = match helpers::plan_variant(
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
    let shape = variant.field_shape();
    let named = shape == 2;
    let fields = variant.fields();
    let mut field_registry = helpers::NameRegistry::new();
    let mut local_index: usize = 0;
    while local_index < fields.len() {
      let field = fields.at(local_index);
      let base_name = if named { field.name().text() } else { "" };
      let field_plan = match helpers::plan_field(
        input,
        MemberRef::Field(field_index),
        base_name,
        named,
        none_rule,
      ) {
        Result::Ok(value) => value,
        Result::Err(diagnostic) => return fail(diagnostic),
      };
      if named && !field_plan.skipped() {
        match field_registry.add(
          field_plan.name(),
          field_plan.origin_span(),
          input.derive_span(),
        ) {
          Result::Ok(()) => {}
          Result::Err(diagnostic) => return fail(diagnostic),
        }
      }
      field_index += 1;
      local_index += 1;
    }
    variant_index += 1;
  }
  if variants.len() == 0 {
    let body = quote_text(
      "let _ = self; let _ = serializer; panic(\"cannot serialize an empty enum\")",
    );
    return serialize_method(target, body);
  }
  let enum_name = quote_string(target.name().text());
  let mut arms = StreamList::new();
  variant_index = 0;
  field_index = 0;
  while variant_index < variants.len() {
    let variant = variants.at(variant_index);
    let variant_plan = match helpers::plan_variant(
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
    let mut pattern: TokenStream;
    let mut statements = StreamList::new();
    let mut emitted: usize = 0;
    if shape == 0 {
      pattern = common::variant_path(target, variant);
    } else if shape == 1 {
      let mut values = StreamList::new();
      let mut local_index: usize = 0;
      while local_index < fields.len() {
        let field = fields.at(local_index);
        let field_plan = match helpers::plan_field(
          input,
          MemberRef::Field(field_index),
          "",
          false,
          none_rule,
        ) {
          Result::Ok(value) => value,
          Result::Err(diagnostic) => return fail(diagnostic),
        };
        if field_plan.skipped() {
          values.push(quote_text("_"));
        } else {
          let binding = common::binding(local_index, "__s");
          let mut entry = StreamList::new();
          entry.push(quote_text("ref "));
          entry.push(binding.to_stream());
          values.push(quote_repeat(entry, quote_empty()));
          statements.push(serialize_field(field, binding.to_stream()));
          emitted += 1;
        }
        field_index += 1;
        local_index += 1;
      }
      let mut parts = StreamList::new();
      parts.push(common::variant_path(target, variant));
      parts.push(quote_text("("));
      parts.push(quote_repeat(values, quote_text(", ")));
      parts.push(quote_text(")"));
      pattern = quote_repeat(parts, quote_empty());
    } else {
      let mut entries = StreamList::new();
      let mut local_index: usize = 0;
      while local_index < fields.len() {
        let field = fields.at(local_index);
        let field_plan = match helpers::plan_field(
          input,
          MemberRef::Field(field_index),
          field.name().text(),
          true,
          none_rule,
        ) {
          Result::Ok(value) => value,
          Result::Err(diagnostic) => return fail(diagnostic),
        };
        let mut entry = StreamList::new();
        entry.push(field.name().to_stream());
        entry.push(quote_text(": "));
        if field_plan.skipped() {
          entry.push(quote_text("_"));
        } else {
          let binding = common::binding(local_index, "__s");
          entry.push(quote_text("ref "));
          entry.push(binding.to_stream());
          let mut field_write = StreamList::new();
          field_write.push(quote_text("serializer.serialize_struct_field("));
          field_write.push(quote_string(field_plan.name()));
          field_write.push(quote_text(")?;"));
          statements.push(quote_repeat(field_write, quote_empty()));
          statements.push(serialize_field(field, binding.to_stream()));
          emitted += 1;
        }
        entries.push(quote_repeat(entry, quote_empty()));
        field_index += 1;
        local_index += 1;
      }
      let mut parts = StreamList::new();
      parts.push(common::variant_path(target, variant));
      parts.push(quote_text(" {"));
      if entries.len() > 0 {
        parts.push(quote_text(" "));
        parts.push(quote_repeat(entries, quote_text(", ")));
        parts.push(quote_text(" "));
      }
      parts.push(quote_text("}"));
      pattern = quote_repeat(parts, quote_empty());
    }
    let mut shape_text: *str = "root::ser::VariantShape::Unit";
    let mut length: usize = 0;
    if shape == 1 {
      if fields.len() == 1 {
        if emitted == 1 {
          shape_text = "root::ser::VariantShape::Newtype";
          length = 1;
        } else {
          shape_text = "root::ser::VariantShape::Unit";
          length = 0;
        }
      } else {
        shape_text = "root::ser::VariantShape::Tuple";
        length = emitted;
      }
    } else if shape == 2 {
      shape_text = "root::ser::VariantShape::Struct";
      length = emitted;
    }
    let mut arm = StreamList::new();
    arm.push(pattern);
    arm.push(quote_text(" => { serializer.serialize_variant("));
    arm.push(enum_name);
    arm.push(quote_text(", "));
    arm.push(quote_string(variant_plan.name()));
    arm.push(quote_text(", "));
    arm.push(quote_text(shape_text));
    arm.push(quote_text(", "));
    arm.push(length.to_stream());
    arm.push(quote_text(")?; "));
    arm.push(quote_repeat(statements, quote_text(" ")));
    arm.push(quote_text("serializer.serialize_variant_end() },"));
    arms.push(quote_repeat(arm, quote_empty()));
    variant_index += 1;
  }
  let mut body = StreamList::new();
  body.push(quote_text("match self { "));
  body.push(quote_repeat(arms, quote_text(" ")));
  body.push(quote_text(" }"));
  serialize_method(target, quote_repeat(body, quote_empty()))
}

/// Builds the derived `serialize` method and wraps it in its `impl`.
@macro_helper
func serialize_method(target: Node, body: TokenStream) -> Outcome<Items> {
  let type_parameter = common::method_type_parameter(target, "SealSerializer");
  let mut signature = StreamList::new();
  signature.push(quote_text("serialize<"));
  signature.push(quote_text(type_parameter.as_str()));
  signature.push(quote_text(": root::ser::Serializer>("));
  signature.push(common::self_param(target));
  signature.push(quote_text(", serializer: *mut "));
  signature.push(quote_text(type_parameter.as_str()));
  signature.push(quote_text(
    ") -> std::result::Result<(), root::error::Error>",
  ));
  let method = common::method(quote_repeat(signature, quote_empty()), body);
  common::finish(
    common::impl_prefix(target, "root::ser::Serialize"),
    method,
    target.name().span(),
  )
}

/// Returns the statement that serializes one field through its own impl.
@macro_helper
func serialize_field(field: Node, value: TokenStream) -> TokenStream {
  let mut parts = StreamList::new();
  parts.push(quote_text("<"));
  parts.push(field.type_syntax().tokens());
  parts.push(quote_text(" as root::ser::Serialize>::serialize("));
  parts.push(value);
  parts.push(quote_text(", serializer)?;"));
  quote_repeat(parts, quote_empty())
}

/// Returns `&(*self).field` for a named field.
@macro_helper
func named_value(field: Node) -> TokenStream {
  let mut parts = StreamList::new();
  parts.push(quote_text("&"));
  parts.push(common::field_access("(*self).", field));
  quote_repeat(parts, quote_empty())
}

/// Returns `&(*self).index` for a positional field.
@macro_helper
func tuple_value(index: usize) -> TokenStream {
  quote_join(quote_text("&"), common::tuple_access(index))
}
