# ADR 0011: Floating-point identity of JSONNumber

- Status: accepted for 2.0.0 (#219)

## Context

1.x kept Swift's round-trip text of every encoded `Double` as the number's
`originalLexeme` (`2.0`). 2.0 builds the number of a `Double` directly from its bits,
without a lexeme, to keep Codable encoding near Foundation's cost. Consumers that
render values (Swift-Liquid, as Ruby Liquid does) need to tell `Double` 2.0 from
`Int` 2, and the sign of a `Double` negative zero, which the decimal value (one
zero) does not carry. Decoding `-0.0` into `Double` also returned positive zero,
unlike Foundation's `JSONDecoder`.

## Decision

1. New read-only `JSONNumber.isFloatingPoint`: true for numbers built from a
   `Double` or `Float` (Codable encoders, `fromFiniteDouble`) and for parsed
   tokens with a fraction or exponent. Equality, hashing, `numericText()` and the
   written spelling ignore it.
2. The mark costs no storage: a constructed floating-point number without spelling
   stores the empty string (never an admitted token, no allocation) in the private
   lexeme slot. `JSONNumber` stays 40 bytes. `originalLexeme` becomes a computed
   property that returns nil for that marker. This changes one line of the public
   API baseline (`let` to `var { get }`); it is source compatible, and the package
   does not promise binary compatibility (no library evolution).
3. A `Double` or `Float` negative zero keeps the lexeme `-0.0`, so `.preserved`
   writes `-0.0` (as 1.x did) and the sign survives `JSON` values.
4. Binary floating-point decoding (Codable and direct) returns negative zero for a
   zero spelled with a leading minus, as Foundation does.
5. `JSONEmitter` writes bytes and sets no mark. Its negative zero takes the same
   text path as the Codable encoder, so both write the same bytes.

## Consequences

- Swift-Liquid and similar consumers can support `"1.14.0"..<"3.0.0"`.
- A `Double` written with `.preserved` spells `2`, not 1.x's `2.0`; the migration
  guide says so.
