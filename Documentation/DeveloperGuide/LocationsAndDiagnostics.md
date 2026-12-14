# Typed locations and structured diagnostics

**Available since the published 1.12.0 release; use 1.12.1 for new integrations. Not in 1.11.0.**

Choose a typed path when the difference between a key and an array index matters.
`JSONLocationComponent` remains the shared authority. `JSONReadCursor.selecting(location:)`
selects relative to an existing cursor, with the same scope, access failure semantics and
meter as typed subscripts. It cannot be used after that scope closes. An empty path is
identity only in a live scope; a present null is not absence.

`JSONPointer.fromLocation(_:limits:)` explicitly erases key/index kind; both `.key("0")`
and `.index(0)` yield `/0`. Reverse with `typedLocation(in:limits:)` only against a
specific immutable root. The root's actual container kind decides interpretation.
Negative indices, illegal array indices and missing targets throw; object keys preserve
exact decoded scalar identity. Conversion and root-relative resolution are separate
finite operations, not a way to reuse a finished meter. A typed path does not prove
that it belongs to a particular document, query result or snapshot.

## Core example

The complete executable source is [DXCCore](../../Examples/DXCConsumer/Sources/DXCCore/main.swift).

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

## Malformed numeric tokens (1.12.1 candidate)

When document parsing rejects a number with `invalidNumber`, the lexer supplies
the zero-based original UTF-8 byte offset of the token's first byte. Standalone
`JSONNumber(parsing:)` still has no source location. The existing streaming
framing adapters retain their absolute-byte and record coordinate conventions.
In whitespace-separated streams, a final pending scalar now reaches the same
EOF validation as the initial document. A whitespace-only tail stays valid;
truncated scalar tokens are not silently discarded.
Resource and cancellation failures retain their original semantics. The
structured diagnostic includes this source location only when explicitly opted in.

## Queries and original source spans

Keep the original `JSONDocument` for source mapping. A query result can contain repeated
occurrences, so never deduplicate locations unless your application explicitly wants that.
A typed path is not a document-owner token; reuse it only when you have established
which root is relevant. Replacing the document's root invalidates its old source map,
even if the replacement value compares equal. Do not recover spans from a Pointer alone.

[DXCPath](../../Examples/DXCConsumer/Sources/DXCPath/main.swift) is the independent example:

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

## Diagnostic projection

`JSONStructuredDiagnostic` is an immutable `Sendable` view, not a replacement error
hierarchy. Retain the original error for specialized associated payload and recovery.
Core `classify` understands core, access, envelope and cancellation errors; other errors
are classified as caller errors without reflection, localization or invoking descriptions.
Use the specialized error's `structuredDiagnostic(includeLocation:limits:)` for the
product-specific family and code. `family` qualifies `code`; `category` is product-local,
not severity. Absent metadata means unknown or omitted, not a synthesized value.

All location fields default to omitted. Opt in only at a disclosure boundary: typed
paths and declaration pointers can contain sensitive keys. Source positions, original
spans, product-relative byte offsets, and schema declaration pointers are distinct.
Never infer a typed instance location from a schema declaration pointer or interpret
an arbitrary byte offset as a span. The metric, domain, inclusive limit, attempted
usage and overflow flag are retained only when the error supplies that information.
Arbitrary caller-provided metric strings and error descriptions are not disclosed.

Projection has an independent finite budget; it can itself fail or be cancelled.
It neither refunds the failed operation's meter nor resumes the failed operation.
A task already cancelled can refuse even a cancellation diagnostic projection.
Completed schema invalidity is a verdict, not an operational failure.

[DXCSchema](../../Examples/DXCConsumer/Sources/DXCSchema/main.swift) shows the difference:

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONSchema

let pointer = try JSONPointer(parsing: "/properties/0")
let failure = JSONSchemaCompilationFailure(.reference, location: pointer)
let d = try failure.structuredDiagnostic(includeLocation: true)
precondition(d.declarationPointer == pointer && d.typedLocation == nil && d.code == "reference")
let compiled = try JSONSchemaCompiler().compileRaw(JSON.parse(#"{"type":"integer"}"#))
let verdict = try compiled.validateDetailed("wrong kind")
precondition(!verdict.isValid) // a completed invalidity is not a thrown error
let op = try JSONSchemaEvaluationFailure(.nonproductiveReference).structuredDiagnostic()
precondition(op.family == "JSONSchemaEvaluationFailure" && op.code == "nonproductiveReference")
let provider = try JSONSchemaProviderFailure.limitExceeded(metric: .metadataBytes, limit: 3, attempted: 4).structuredDiagnostic()
precondition(provider.resourceMetric == "metadataBytes" && provider.resourceAttemptedUsage == 4)
print("DXC Schema PASS")
```

All eight independent targets are in [Examples/DXCConsumer](../../Examples/DXCConsumer/Package.swift).
The source-bound native Debug/Release qualification is a separate admission gate.
