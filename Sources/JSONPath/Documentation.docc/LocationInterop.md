# Query occurrences and typed locations

These interfaces belong to the 1.12 development candidate, not the published 1.11.0 tag.

Keep the original document and repeated query occurrences. Select each match's typed
location in a live read scope, recover source spans only from that document's own map,
and use explicit Pointer conversion when interoperating with RFC 6901. Reverse the
Pointer against a concrete root; numeric object keys are not inferred array indices.
A typed path does not certify root ownership. Replacing the root invalidates the old
map. The query compilation diagnostic carries a query-relative byte offset only when
location disclosure is enabled; it is not an instance source span.

```swift
// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSON
import JSONPath

let document = try JSONParser().parseDocument(Data(#"{"0":[null,42]}"#.utf8))
let query = try JSONPathCompiler().compile("$['0'][0,0,1]")
let matches = try query.evaluate(document.root)
precondition(matches.count == 3 && matches[0].location == matches[1].location)
for match in matches {
    let value = try document.read { try $0.selecting(location: match.location).requiredValue() }
    let span = try document.sourceMap?.span(at: match.location)
    let pointer = try JSONPointer.fromLocation(match.location)
    let path = try pointer.typedLocation(in: document.root)
    precondition(value == match.value && span != nil && path == match.location)
}
precondition(document.replacingRoot(document.root).sourceMap == nil)
do {
    _ = try JSONPathCompiler().compile("$[")
    fatalError("Expected invalid query")
} catch let error as JSONPathCompilationFailure {
    let d = try error.structuredDiagnostic(includeLocation: true)
    precondition(d.byteOffset == error.byteOffset && d.sourceLocation == nil)
}
print("DXC Path PASS")
```
