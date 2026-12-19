# ADR 0006: Foundation-style coders on shared coding options

- Status: accepted for 2.0.0 (owner decisions 2026-12-16: Foundation-like Codable
  bridge; 2026-12-18: names `JSON.Decoder` / `JSON.Encoder`)

## Context

Swift developers know `JSONDecoder`/`JSONEncoder` and their strategy properties.
Swift-JSON offered `JSONParser().decode(_:from:coding:)` with three date and two
data strategies, so switching from Foundation meant learning a second vocabulary.
`JSONDecoder` itself can't be reused as a name: apps import Foundation too.

## Decision

1. `JSON.Decoder` and `JSON.Encoder` are `Sendable` structs nested in `JSON`, with
   Foundation's property names (`dateDecodingStrategy`, `keyEncodingStrategy`,
   `outputFormatting`, ...). They forward to one `JSONCodingOptions`, which the
   parser, writer and direct path share. `JSON.decode(_:from:)` and
   `JSON.encode(_:)` are the one-line forms.
2. Strategies are enums on `JSONCodingOptions` and work in both directions:
   dates (adds milliseconds, `formatted`, `custom`), data (`custom`), keys
   (`useDefaultKeys`, `snakeCase`, `custom`) and non-finite floats
   (`throw`, `convertToString`). Custom conversions map to and from `JSON` values,
   so the Codable path and the direct `JSONReader`/`JSONEmitter` path apply them alike.
3. Key strategies apply to Codable members only. String-keyed dictionaries keep
   their keys (as in Foundation). Decoding looks a member up by its converted
   model name first, then by converting each JSON name, so `imageURL` and
   `image_url` round-trip. A model that is also direct-coded takes the Codable
   path when a key strategy is set.
4. Inside `extension JSON`, the protocols need `Swift.Decoder`/`Swift.Encoder`.

## Consequences

Migration from Foundation is a rename plus `var`. Adding enum cases is source
breaking for exhaustive switches; that is acceptable in 2.0. The default path
pays one boolean check per keyed container call for key strategies.
