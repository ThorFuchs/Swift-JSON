# ADR 0005: Direct model coding with JSONReader/JSONDecodable and JSONEmitter/JSONEncodable

- Status: accepted for 2.0.0 (owner decision 2026-12-17: direct macro path in 2.0)

## Context

Codable decoding goes through `Decoder` existentials, generic container boxes,
coding-key strings and a tape of the whole input. Swift-JSON's Codable path now
costs about what Foundation's `JSONDecoder` costs; the remaining overhead is in
Codable itself. swift-serialization ("New Codable") and Rust's serde show the
faster shape: macro-generated code that the parser drives in one pass. An
architecture spike measured 3-6x fewer instructions than Foundation on twitter,
citm_catalog and canada with that shape.

## Decision

1. The core `JSON` product gets `JSONDecodable` (`static func decode(from:
   inout JSONReader) throws -> Self`) and `JSONReader`, a non-copyable reader over
   a complete buffer. Models ask it for values in document order; objects match
   member names through a static `JSONFieldTable` (declaration order first, then
   one hash probe), with a `JSONObjectState` bitset for duplicate fields.
2. `@JSONCodable` in a separate Swift-JSON-Macros package generates the
   conformances (swift-syntax stays out of the core). Hand-written conformances
   use the same API.
3. The reader shares the lexer of the complete-buffer parser and charges the
   same ceilings at the same points, so it accepts the documents the Codable path
   accepts: grammar and JSONC syntax, duplicate keys in every object (also skipped
   ones), depth, node, member, item, text and number ceilings. It keeps no tape,
   so it retains less and may admit slightly more at the `retainedBytes` ceiling.
   Work totals are implementation-defined (D3).
4. Failures keep the Codable path's shape. When decoding fails, the parser checks
   the input once more, and its syntax or resource failure wins as on the Codable
   path; otherwise a `DecodingError` with the reader's coding path stands. Model
   failures are reported in document order.
5. Unknown members are skipped by default; `JSONCodingOptions.unknownMembers =
   .reject` fails at the first one.
6. `JSONParser.decode` picks the direct path for `JSONDecodable` types, also when
   they are `Decodable` too. `throws` stays untyped until the 2.0 typed-throws
   work (#170) settles the error type; cancellation stays `CancellationError`.
7. `Date` and `Data` follow `JSONCodingOptions.dateStrategy` and `dataStrategy`;
   `URL` and `Decimal` use Foundation's JSON forms, as on the Codable path. A field
   type that is only `Decodable` is read through the Codable decoder for that
   value (`JSONReader.decode(_:)` picks it by overload), with the same strategies,
   `userInfo` and coding path. The macro package follows in a later 2.0 step.
8. Encoding mirrors decoding: `JSONEncodable` (`func encode(to: inout JSONEmitter)`)
   writes straight to bytes through `JSONEmitter`, with pre-quoted field names from
   the `JSONFieldTable`. The bytes equal `JSONWriter.encode` of the Codable model
   for every writing option (indentation, sorted keys, number spelling); sorted
   objects are reordered when they close. The emitter keeps no value tree and
   charges no more than the Codable path, so it succeeds whenever that path does,
   and still enforces depth, node, member, item, text, output and retained-byte
   ceilings. `JSONWriter.encode` picks it for `JSONEncodable` types.

## Consequences

Model decoding no longer needs Codable for speed: on Linux the hand-written
conformances decode twitter in 40M instructions, citm_catalog in 89M and canada in
220M (Foundation 71M, 231M, 432M) and encode them in 18M, 39M and 183M (Foundation
56M, 177M, 537M). The reader is public API and must stay stable
for generated code: new reader methods are additive. A differential test holds the
reader to the Codable path on valid, invalid and mutated inputs and on a sweep of
every grammar and text ceiling.
