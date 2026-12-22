# Developer tasks for JSONCommands

Runnable public examples using the shipped 1.11.0 surface.

Choose the smallest operation first; each example is a complete executable,
not a fragment requiring a hidden fixture or an internal import. Explicit limits,
failure, coverage and ownership boundaries remain part of the owning contract.

## Everyday

Start with the smallest public operation and a complete example.

### Run a swift-json command in your app

Products: `JSON`, `JSONCommands`. Imports: `JSON`, `JSONCommands`.

Run the CLI's jsonpath and validate commands in-process and get exactly the bytes, diagnostics and exit status the executable produces.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONCommands

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
let store = #"{"book": [{"title": "Sayings", "price": 8.95}, {"title": "Sword", "price": 12.99}]}"#
let matches = try await JSONCommand.jsonPath("$.book[?@.price < 10].title").run(on: store).get().jsonPathMatches()
try expect(matches.map(\.path) == ["$['book'][0]['title']"] && matches[0].value == .string("Sayings"))
let schema = Array(#"{"type": "object", "required": ["book"]}"#.utf8)
let invalid = await JSONCommand.validate(schema: schema).run(on: "{}")
try expect(invalid.exitStatus == 1 && invalid.failure == nil)
let broken = await JSONCommand.jsonPath("$[").run(on: store)
try expect(broken.exitStatus == 3 && broken.failure?.category == .compile && broken.diagnosticsText.hasPrefix("swift-json: compile: "))
print("DX-A run-commands PASS")
```

**Boundary.** Commands read only the document and the files they carry; nothing touches the file system or the process. Failures are results with a category, code and exit status, and get() throws them.
