# Generate Swift types

Start a model from a schema or from sample data instead of an empty file.

```swift
import JSON
import JSONCodeGen
import JSONSchema

let records = try JSONParser().parse(#"[{"id":1,"first_name":"Ada"},{"id":2,"first_name":null}]"#).arrayValue ?? []
let schema = try JSONSchemaInference.infer(from: records)
let source = try JSONSwiftGenerator(options: .init(rootName: "User")).source(for: schema)
```

`source` is a complete Swift file:

```swift
struct User: Codable, Hashable, Sendable {
    var id: Int
    var firstName: String?

    private enum CodingKeys: String, CodingKey {
        case id
        case firstName = "first_name"
    }
}
```

The same schema and options always give the same text, so you can commit the file and
compare it in a test. Names, descriptions and enum values from the schema are written as
identifiers, comments and escaped literals; they never become code.

## How a schema maps to Swift

| Schema | Swift |
| --- | --- |
| object with `properties` | struct, with members in schema order |
| object without `properties` | `[String: Value]` from `additionalProperties`, else `[String: JSON]` |
| not in `required`, or may be `null` | optional |
| `enum` or `const` of strings | enum with `String` raw values |
| `integer` | `Int`; a declared bound beyond 64 bits gives `Decimal` or `JSONNumber` |
| `number` | `Decimal`, or as ``JSONSwiftOptions/numbers`` says |
| `date-time`, `uuid`, `uri` | `Date`, `UUID`, `URL`, unless ``JSONSwiftOptions/usesFormatTypes`` is off |
| `$ref` with a JSON Pointer | one top-level type per target |
| `anyOf` or `oneOf` of one schema and `null` | optional |
| anything else, such as a string or a number | `JSON`, with a comment that says why |

A struct cannot contain itself directly. A member that would do so becomes a `JSON`
value; recursion through an array or a dictionary keeps its type.

## What to check

- Types express structure. Rules such as `minimum` or `pattern` are not part of them;
  validate with the schema where they matter.
- `Date` members need a coder with the date strategy `.iso8601`.
- Encoding leaves out members that are `nil`. If the schema requires a member that may be
  `null`, the encoded document lacks it.
- An inferred schema knows only its samples. A member that happened to be present
  everywhere is not optional.
