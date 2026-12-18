# Direct model coding

Decode and encode Swift models straight from and to bytes, without Codable containers or a value tree.

## Overview

Codable decoding goes through `Decoder` containers, coding-key strings and a
parsed representation of the whole input. ``JSONDecodable`` and ``JSONEncodable``
skip all of that: the model asks a ``JSONReader`` for its values in document
order, and writes its values into a ``JSONEmitter`` that produces the output
bytes directly. Names are matched through a static ``JSONFieldTable``.

The direct path keeps the guarantees of the Codable path. It accepts the same
documents, charges the same ``JSONLimits`` ceilings, throws the same failures and
writes the same bytes. It is the fast path: on Linux, decoding the twitter,
citm_catalog and canada benchmark documents takes 40, 89 and 220 million
instructions, compared with 71, 231 and 432 million for Foundation's
`JSONDecoder`.

## Generate conformances with @JSONCodable

The Swift-JSON-Macros package generates both conformances. It is a separate
package because macros need swift-syntax; the JSON product has no dependencies.

```swift
import JSONMacros

@JSONCodable
struct User {
    var id: Int
    @JSONName("display_name") var name: String
    var email: String?
}

let user = try JSONParser().decode(User.self, from: data)
let bytes = try JSONWriter().encode(user)
```

Stored properties become members named like the property, or as `@JSONName`
says. Optional properties may be absent or `null` and are left out when `nil`;
every other property is required, as with synthesized `Codable`.

``JSONParser`` and ``JSONWriter`` pick the direct path for every `JSONDecodable`
or `JSONEncodable` type, also when the type is `Codable` too. A model can adopt
the macro without changing its call sites.

## Write a conformance by hand

Hand-written conformances use the same API as generated ones. A decoder reads
exactly one value:

```swift
struct Point { var x: Double; var y: Double? }

extension Point: JSONDecodable, JSONEncodable {
    static let fields = JSONFieldTable(["x", "y"])

    static func decode(from reader: inout JSONReader) throws -> Point {
        var x: Double?, y: Double?
        var object = try reader.beginObject()
        while let field = try reader.nextField(in: fields, &object) {
            switch field {
            case 0: x = try reader.decode(Double.self)
            case 1: y = try reader.decodeNil() ? nil : reader.decode(Double.self)
            default: try reader.skipValue()
            }
        }
        guard let x else { throw reader.missingField(0, in: fields) }
        return Point(x: x, y: y)
    }

    func encode(to emitter: inout JSONEmitter) throws {
        try emitter.beginObject()
        try emitter.writeKey(0, in: Self.fields); try emitter.encode(x)
        if let y { try emitter.writeKey(1, in: Self.fields); try emitter.encode(y) }
        try emitter.endObject()
    }
}
```

``JSONReader/nextField(in:_:)`` returns the field's index in the table, `-1`
for a member outside the table (skip its value, as the `default` case does), or
`nil` after the closing brace. With `unknownMembers = .reject` it throws at an
unknown member instead. A key
that appears twice is a syntax error, as everywhere in Swift-JSON. Arrays use
``JSONReader/beginArray()`` and ``JSONReader/nextElement()``; objects with
arbitrary keys use ``JSONReader/nextKey()``.

Swift scalars, `String`, ``JSON``, ``JSONNumber``, `Optional`, `Array`, and
`Dictionary` with `String` keys already conform. A property type that is only
`Codable` goes through Swift-JSON's Codable coders for that one value, with the
same options and coding path.

## Options

``JSONCodingOptions`` applies to both paths:

- `dateStrategy` and `dataStrategy` decide how `Date` and `Data` are written and
  read. `URL` and `Decimal` use Foundation's JSON forms.
- `limits` is intersected with the parser's or writer's limits.
- `unknownMembers` is `.ignore` by default, which skips members a model does not
  know after checking them like any other value. `.reject` fails at the first
  unknown member instead. Codable models always ignore unknown members.

``JSONWritingOptions`` (indentation, sorted keys, number spelling) works as for
Codable models; the bytes are identical.

## Failures

Syntax and resource failures throw ``JSONFailure``, exactly as on the Codable
path. Model failures (a missing field, a type mismatch, a value out of range)
throw `DecodingError` or `EncodingError` with the coding path of the value.
Both paths use untyped `throws`.

## Topics

### Decoding

- ``JSONDecodable``
- ``JSONReader``
- ``JSONObjectState``

### Encoding

- ``JSONEncodable``
- ``JSONEmitter``

### Field names

- ``JSONFieldTable``
