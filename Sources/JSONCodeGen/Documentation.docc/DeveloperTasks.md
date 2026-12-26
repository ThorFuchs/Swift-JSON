# Developer tasks for JSONCodeGen

Runnable public examples using the shipped 1.11.0 surface.

Choose the smallest operation first; each example is a complete executable,
not a fragment requiring a hidden fixture or an internal import. Explicit limits,
failure, coverage and ownership boundaries remain part of the owning contract.

## Everyday

Start with the smallest public operation and a complete example.

### Generate Swift types from data

Products: `JSON`, `JSONSchema`, `JSONCodeGen`. Imports: `JSON`, `JSONSchema`, `JSONCodeGen`.

Infer a schema from sample records and write Codable types that decode them.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONSchema
import JSONCodeGen

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
let records = try JSONParser().parse(#"[{"id":1,"first_name":"Ada"},{"id":2,"first_name":null,"tags":["x"]}]"#).arrayValue ?? []
let schema = try JSONSchemaInference.infer(from: records)
let source = try JSONSwiftGenerator(options: .init(rootName: "User")).source(for: schema)
try expect(source.contains("struct User: Codable, Hashable, Sendable {"))
try expect(source.contains("var id: Int\n") && source.contains("var firstName: String?\n") && source.contains("var tags: [String]?\n"))
try expect(source.contains(#"case firstName = "first_name""#))
print("DX-A generate-swift-types PASS")
```

**Boundary.** The types express structure only: rules such as minimum or pattern need the schema. What Swift types cannot express becomes a JSON value with a comment.
