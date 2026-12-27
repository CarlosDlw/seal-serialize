// expected-code: macro
// expected-error: unknown `@rename_all` case: expected lowercase, UPPERCASE, snake_case, SCREAMING_SNAKE_CASE, camelCase, PascalCase, kebab-case, or SCREAMING-KEBAB-CASE
use serialization::Serialize;

@derive(Serialize)
@rename_all("title case")
struct Config {
  value: i32,
}
