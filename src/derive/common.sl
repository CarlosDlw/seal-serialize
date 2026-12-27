//! Shared token construction for the serialization derives.
//!
//! Every derive writes an `impl` header from the annotated declaration and
//! then fills the body with tokens the caller wrote. The helpers here keep the
//! parameter list, self type, `where` clause, and member patterns in one place
//! so the two derives cannot drift apart.
//!
//! The helpers never re-lex a caller's type or name. A field type is spliced
//! as the tokens the caller wrote, so a name resolves where the declaration
//! was written, not where the macro is defined.

module derive::common;

use std::supermacro::Items;
use std::supermacro::Node;
use std::supermacro::Outcome;
use std::supermacro::StreamList;
use std::supermacro::TokenStream;
use std::supermacro::fresh_ident;
use std::supermacro::Ident;
use std::supermacro::quote::quote_at;
use std::supermacro::quote::quote_empty;
use std::supermacro::quote::quote_join;
use std::supermacro::quote::quote_repeat;
use std::supermacro::quote::quote_text;
use std::string::String;

/// The tag of a `where` clause in the syntax tree.
const WHERE_CLAUSE: usize = 27;

/// The tag of a lifetime token.
const LIFETIME: usize = 89;

/// The tag of a comma token.
const COMMA: usize = 39;

/// The tag of the `const` keyword token.
const CONST: usize = 30;

/// Returns whether `param` is a region parameter.
@macro_helper
internal func is_region(param: Node) -> bool {
  let tokens = param.tokens();
  if tokens.is_empty() {
    return false;
  }
  tokens.at(0).kind() == LIFETIME
}

/// Returns whether `param` is a const parameter.
@macro_helper
internal func is_const_parameter(param: Node) -> bool {
  let tokens = param.tokens();
  if tokens.is_empty() {
    return false;
  }
  tokens.at(0).kind() == CONST
}

/// Returns whether `param` is a type parameter.
@macro_helper
internal func is_type_parameter(param: Node) -> bool {
  !is_region(param) && !is_const_parameter(param)
}

/// Returns the parameter list of `target`, or nothing when it wrote none.
@macro_helper
internal func generics(target: Node) -> TokenStream {
  let params = target.generics();
  if params.len() == 0 {
    return quote_empty();
  }
  let mut values = StreamList::new();
  let mut index: usize = 0;
  while index < params.len() {
    values.push(params.at(index).tokens());
    index += 1;
  }
  let mut parts = StreamList::new();
  parts.push(quote_text("<"));
  parts.push(quote_repeat(values, quote_text(", ")));
  parts.push(quote_text(">"));
  quote_repeat(parts, quote_empty())
}

/// Returns the self type of `target`, with every parameter as an argument.
@macro_helper
internal func self_type(target: Node) -> TokenStream {
  let name = target.name().to_stream();
  let params = target.generics();
  if params.len() == 0 {
    return name;
  }
  let mut values = StreamList::new();
  let mut index: usize = 0;
  while index < params.len() {
    values.push(params.at(index).name().to_stream());
    index += 1;
  }
  let mut parts = StreamList::new();
  parts.push(name);
  parts.push(quote_text("<"));
  parts.push(quote_repeat(values, quote_text(", ")));
  parts.push(quote_text(">"));
  quote_repeat(parts, quote_empty())
}

/// Returns the `where` clause of `target`, extended with `trait_path` bounds.
///
/// Written predicates come first and keep their order. Every type parameter
/// then receives the bound; region and const parameters receive none.
@macro_helper
internal func where_clause(target: Node, trait_path: *str) -> TokenStream {
  let defaults = Vec::<TokenStream>::new();
  where_clause_with_defaults(target, trait_path, defaults)
}

/// Returns the `where` clause with an additional `Default` predicate per type.
///
/// The default types are the field types that need `core::default::Default` for
/// a skipped or missing field. A duplicate field type adds one predicate only.
@macro_helper
internal func where_clause_with_defaults(
  target: Node,
  trait_path: *str,
  defaults: Vec<TokenStream>,
) -> TokenStream {
  let params = target.generics();
  let mut predicates = StreamList::new();
  let children = target.children();
  let mut index: usize = 0;
  while index < children.len() {
    let child = children.at(index);
    if child.kind().tag() == WHERE_CLAUSE {
      let tokens = child.tokens();
      let mut end = tokens.len();
      if end > 1 && tokens.at(end - 1).kind() == COMMA {
        end -= 1;
      }
      if end > 1 {
        predicates.push(tokens.slice(1, end));
      }
    }
    index += 1;
  }
  index = 0;
  while index < params.len() {
    let param = params.at(index);
    if is_type_parameter(param) {
      let mut parts = StreamList::new();
      parts.push(param.name().to_stream());
      parts.push(quote_text(": "));
      parts.push(quote_text(trait_path));
      predicates.push(quote_repeat(parts, quote_empty()));
    }
    index += 1;
  }
  let mut seen = Vec::<String>::new();
  index = 0;
  while index < defaults.len() {
    let tokens = defaults[index];
    let mut text = String::new();
    text.push_str(tokens.to_text());
    let mut duplicate = false;
    let mut seen_index: usize = 0;
    while seen_index < seen.len() {
      if seen[seen_index].as_str() == text.as_str() {
        duplicate = true;
      }
      seen_index += 1;
    }
    if !duplicate {
      seen.push(text);
      let mut parts = StreamList::new();
      parts.push(tokens);
      parts.push(quote_text(": core::default::Default"));
      predicates.push(quote_repeat(parts, quote_empty()));
    }
    index += 1;
  }
  if predicates.len() == 0 {
    return quote_empty();
  }
  let mut parts = StreamList::new();
  parts.push(quote_text("where "));
  parts.push(quote_repeat(predicates, quote_text(", ")));
  quote_repeat(parts, quote_empty())
}

/// Returns `impl<...> Trait for Name<...> where ...`.
@macro_helper
internal func impl_prefix(target: Node, trait_path: *str) -> TokenStream {
  let defaults = Vec::<TokenStream>::new();
  impl_prefix_with_defaults(target, trait_path, defaults)
}

/// Returns `impl<...> Trait for Name<...> where ...` with default predicates.
@macro_helper
internal func impl_prefix_with_defaults(
  target: Node,
  trait_path: *str,
  defaults: Vec<TokenStream>,
) -> TokenStream {
  let mut parts = StreamList::new();
  parts.push(quote_text("impl"));
  parts.push(generics(target));
  parts.push(quote_text(" "));
  parts.push(quote_text(trait_path));
  parts.push(quote_text(" for "));
  parts.push(self_type(target));
  parts.push(where_clause_with_defaults(target, trait_path, defaults));
  quote_repeat(parts, quote_empty())
}

/// Returns `self: *SelfTy`, the receiver every derived method writes.
@macro_helper
internal func self_param(target: Node) -> TokenStream {
  let mut parts = StreamList::new();
  parts.push(quote_text("self: *"));
  parts.push(self_type(target));
  quote_repeat(parts, quote_empty())
}

/// Returns `func signature { body }`.
@macro_helper
internal func method(signature: TokenStream, body: TokenStream) -> TokenStream {
  let mut parts = StreamList::new();
  parts.push(quote_text("func "));
  parts.push(signature);
  parts.push(quote_text(" { "));
  parts.push(body);
  parts.push(quote_text(" }"));
  quote_repeat(parts, quote_empty())
}

/// Wraps `prefix` and `body` as one emitted `impl` item.
///
/// The generated tokens report at `span`, the declaration's name token, so a
/// compiler diagnostic on the generated implementation names the caller's
/// declaration instead of the derive library's source.
@macro_helper
internal func finish(prefix: TokenStream, body: TokenStream, span: usize) -> Outcome<Items> {
  let mut parts = StreamList::new();
  parts.push(prefix);
  parts.push(quote_text(" { "));
  parts.push(body);
  parts.push(quote_text(" }"));
  let tokens = quote_at(quote_repeat(parts, quote_empty()), span);
  let expansion: std::supermacro::Expansion<Items> =
    std::supermacro::Expansion::of(tokens);
  std::supermacro::ok(expansion)
}

/// Returns `Name::Variant`.
@macro_helper
internal func variant_path(target: Node, variant: Node) -> TokenStream {
  let mut parts = StreamList::new();
  parts.push(target.name().to_stream());
  parts.push(quote_text("::"));
  parts.push(variant.name().to_stream());
  quote_repeat(parts, quote_empty())
}

/// Returns `prefix` followed by the field's name.
@macro_helper
internal func field_access(prefix: *str, field: Node) -> TokenStream {
  let mut parts = StreamList::new();
  parts.push(quote_text(prefix));
  parts.push(field.name().to_stream());
  quote_repeat(parts, quote_empty())
}

/// Returns a fresh binding named `prefix` followed by `index`.
@macro_helper
internal func binding(index: usize, prefix: *str) -> Ident {
  let mut name = String::new();
  name.push_str(prefix);
  write_number(&mut name, index);
  fresh_ident(name.as_str(), 0)
}

/// Returns a decimal spelling of `value`.
@macro_helper
internal func number_text(value: usize) -> String {
  let mut text = String::new();
  write_number(&mut text, value);
  text
}

/// Writes `value` in decimal without building a string first.
@macro_helper
internal func write_number(body: *mut String, value: usize) {
  let digits: [char; 10] = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9'];
  if value >= 10 {
    write_number(body, value / 10);
  }
  body.push(digits[value % 10]);
}

/// Returns `(*self).index`, the place of a positional struct field.
@macro_helper
internal func tuple_access(index: usize) -> TokenStream {
  let number = number_text(index);
  quote_join(quote_text("(*self)."), quote_text(number.as_str()))
}

/// Returns a method type-parameter name that cannot collide with `target`.
///
/// A declaration may name its own type or const parameter `SealSerializer`, so
/// the method generic is chosen after reading the parameter list.
@macro_helper
internal func method_type_parameter(target: Node, base: *str) -> String {
  let mut name = String::new();
  name.push_str(base);
  while parameter_conflicts(target, name.as_str()) {
    name.push('_');
  }
  name
}

/// Returns whether any generic parameter of `target` is named `candidate`.
@macro_helper
internal func parameter_conflicts(target: Node, candidate: *str) -> bool {
  let params = target.generics();
  let mut index: usize = 0;
  while index < params.len() {
    if params.at(index).name().text() == candidate {
      return true;
    }
    index += 1;
  }
  false
}
