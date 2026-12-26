# ADR 0020: Generating Swift types

- Status: accepted for 2.2.0 (issue #184)

## Context

People start a Swift model from a schema or from sample data. ADR 0019 turns data into a
schema, so one generator that reads a schema serves both.

## Decision

1. A new product `JSONCodeGen` holds `JSONSwiftGenerator`. It returns the text of one
   Swift file for a `JSONSchemaDocument`. It is separate from JSONSchema because apps
   that validate do not need it, and it depends on JSON and JSONSchema only.
2. The schema compiler runs first. An invalid schema, or one that needs other documents,
   fails there; the generator has no second opinion on what a schema means.
3. Nothing is dropped silently from a member's type. What Swift types cannot express,
   such as `string` or `number` at one place, several alternatives or `allOf`, becomes a
   `JSON` value with a comment that names the reason. Rules on values, such as
   `minimum`, are not part of the types and are left to validation.
4. Names follow Swift style: `first_name` becomes `firstName`. `CodingKeys` are written
   for a struct as soon as one name differs from its key. The issue asked for them only
   where a key is no Swift identifier; `var first_name` would be the result.
5. Types nest in the type that uses them and are named after their member, with the
   singular for array elements. Targets of `$ref` are top-level types, once each. Nested
   types never reuse a name from further out, so no name changes its meaning.
6. A struct that would contain itself gets a `JSON` member at that place. Recursion
   through arrays and dictionaries keeps its type. An indirect box would need a runtime
   type of its own. What nests deeper than 32 levels becomes `JSON` as well: such types
   are of no use, and the bound keeps the recursion within small thread stacks.
7. `integer` is `Int`, unless a declared bound exceeds 64 bits. `number` is `Decimal` by
   default because `Double` changes values; `Double` and `JSONNumber` are options.
8. All schema text passes through functions that write identifiers, escaped literals or
   comment lines. It cannot become code.
9. The text is deterministic. Committed examples are compiled and round-tripped by the
   tests with `JSON.Decoder` and Foundation's `JSONDecoder`.
10. `swift-json types` reads data by default and a schema with `--from-schema`.

## Consequences

- Synthesized `Codable` leaves out members that are `nil`. A member that is required and
  may be `null` is therefore missing in the output. A hand-written `encode(to:)` in every
  struct was judged worse than this documented limit.
- Better names or mappings change generated text. That is not an API change, but it
  belongs in the changelog.
- TypeScript, optional in the issue, is not part of this decision. `SwiftModel` separates
  reading the schema from writing the source, so a second writer can follow.
