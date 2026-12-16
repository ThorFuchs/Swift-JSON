# ADR 0003: Typed DSLs for Swift-JSON 2.0

- Status: accepted by the maintainer on 2026-12-16 (schema style chosen in the project thread)
- Tracking: [#176 DSL namespaces](https://github.com/ThorFuchs/Swift-JSON/issues/176), part of the 2.0 API wave [#180](https://github.com/ThorFuchs/Swift-JSON/issues/180)

## Context

The 1.x DSLs used free functions (`object`, `array`, `document`) and short type
names (`Field`, `Element`, `Schema`, `Property`, `Rule`, `Definition`). Those names
collide with common app types, SwiftData's `Schema` among them. The schema DSL was
a list of keyword calls (`Schema.type(.string)`, `Schema.minLength(1)`), so a keyword
that does not fit the declared type (`minItems` on a string) compiled silently.

## Decision

1. **Value DSL.** `JSON.makeObject { JSONField(…) }` and `JSON.makeArray { JSONElement(…) }`.
   The builders are not named `JSON.object`/`JSON.array`, and they are not `JSON`
   initializers: in Swift 6.4 a static method that shares its base name with an
   enum case, or an initializer overload, makes the compiler report "failed to
   produce diagnostic for expression" for any mistake inside the block.
2. **Schema DSL.** Schemas are typed components with SwiftUI-style modifiers:
   `JSONObjectSchema { JSONProperty("name", required: true) { JSONStringSchema().minLength(1) } }`.
   Each typed component writes its `type` and offers only the keywords that fit it.
   `JSONAnySchema`, `JSONReference` and the compositions write no `type` and offer
   every keyword. `keyword(_:_:)` and `JSONRawSchema` keep the full vocabulary
   reachable. `.document(limits:)` finalizes through the same checked ledger as 1.x.
3. **Exact, not repaired.** Grouped keywords (`type`, `required`, `properties`,
   `$defs`, …) collect contributions at their first position; a name written twice is
   kept twice and rejected by the compiler, like a keyword written twice.

## Consequences

Every 1.x DSL call site changes; `Documentation/Migration/2.0.md` lists the edits.
Wrong keyword placement is now a compile error (`JSONArraySchema().minLength(1)` has
no member `minLength`), covered by `Tests/CompileNegative/DualDSL`.
