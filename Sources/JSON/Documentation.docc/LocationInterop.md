# Typed locations and structured diagnostics

These interfaces belong to the 1.12 development candidate, not the published 1.11.0 tag.

Select relative typed components inside a live read scope with
`JSONReadCursor.selecting(location:)`. The same meter and typed subscript error
semantics apply. Empty paths preserve a live cursor; null remains present.
`JSONPointer.fromLocation(_:limits:)` explicitly erases the key/index distinction.
`JSONPointer.typedLocation(in:limits:)` recovers the path only against a concrete
admitted root, using the actual container kind. A path is not an ownership proof.
Keep the original document for source maps; a replacement root has no old map.

``JSONStructuredDiagnostic`` is a separate immutable projection. Use its family and
code together and keep the original error for handling. Location fields are opt-in;
keys can be sensitive. Projection has independent finite limits and may fail or be
cancelled. It never invokes arbitrary error descriptions, refunds a failed operation,
or converts an arbitrary offset to a span. Specialized products expose typed adapters.

```swift
// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSON

let document = try JSONParser().parseDocument(Data(#"{"0":[null]}"#.utf8))
let location: [JSONLocationComponent] = [.key("0"), .index(0)]
let pointer = try JSONPointer.fromLocation(location)
let resolved = try pointer.typedLocation(in: document.root)
let value = try document.read { try $0.selecting(location: location).requiredValue() }
precondition(pointer.string == "/0/0" && resolved == location && value == .null)
do {
    _ = try document.read { try $0.selecting(location: location + [.key("missing")]) }
    fatalError("Expected wrong-kind failure")
} catch let error as JSONAccessFailure {
    let brief = try JSONStructuredDiagnostic.classify(error)
    let located = try error.structuredDiagnostic(includeLocation: true)
    precondition(brief.typedLocation == nil && located.typedLocation == error.path)
    precondition(located.family == "JSONAccessFailure" && located.code == "wrongKind")
    precondition(JSONDiagnostic(error).failure == error.cause)
}
print("DXC Core PASS")
```
