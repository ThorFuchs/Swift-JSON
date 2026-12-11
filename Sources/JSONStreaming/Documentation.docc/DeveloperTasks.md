# Developer tasks for JSONStreaming

Runnable public examples using the shipped 1.11.0 surface.

Choose the smallest operation first; each example is a complete executable,
not a fragment requiring a hidden fixture or an internal import. Explicit limits,
failure, coverage and ownership boundaries remain part of the owning contract.

## Everyday

Start with the smallest public operation and a complete example.

### Read strict line-framed records

Products: `JSON`, `JSONStreaming`. Imports: `JSON`, `JSONStreaming`.

Read two short NDJSON records using a caller-owned chunk sequence; accept the valid final record at EOF without LF.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONStreaming

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
struct Chunks: AsyncSequence, Sendable {
    typealias Element = JSONByteChunk
    struct Iterator: AsyncIteratorProtocol {
        var bytes: [UInt8]
        var offset = 0
        mutating func next() async -> JSONByteChunk? {
            guard offset < bytes.count else { return nil }
            defer { offset += 1 }
            return JSONByteChunk([bytes[offset]])
        }
    }
    let bytes: [UInt8]
    func makeAsyncIterator() -> Iterator { Iterator(bytes: bytes) }
}
// Keep the non-Sendable iterator in one invocation-owned async scope.
func runStreamingWitness() async throws {
    var iterator = NDJSONValueSequence(Chunks(bytes: Array("1\nnull".utf8))).makeAsyncIterator()
    var values: [JSON] = []
    while let value = try await iterator.next() { values.append(value) }
    try expect(values == [1, .null])
    let terminal = try await iterator.next()
    try expect(terminal == nil)
    print("DX-A ndjson PASS")
}
try await runStreamingWitness()
```

**Boundary.** Blank or malformed records fail. Keep the mutable async iterator local to one invocation; no concurrent next calls. Arrays collected by the caller are caller-owned retention; this fixed two-record example is not an unlimited collection API.

## Control

Choose explicit limits, reports, plans, policies and evidence when they matter.

### Read and write RFC 7464 text sequences

Products: `JSON`, `JSONStreaming`. Imports: `Foundation`, `JSON`, `JSONStreaming`.

Encode two exact values with leading RS and trailing LF, then pull the exact texts back.

```swift
// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSON
import JSONStreaming

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }

struct Chunks: AsyncSequence, Sendable {
    typealias Element = JSONByteChunk
    struct Iterator: AsyncIteratorProtocol {
        var bytes: [UInt8]
        var offset = 0
        mutating func next() async -> JSONByteChunk? {
            guard offset < bytes.count else { return nil }
            defer { offset += 1 }
            return JSONByteChunk([bytes[offset]])
        }
    }
    let bytes: [UInt8]
    func makeAsyncIterator() -> Iterator { Iterator(bytes: bytes) }
}
func roundTrip() async throws {
    let data = try JSONTextSequenceWriter().encode([1, .null])
    try expect(Array(data) == [0x1e, 0x31, 0x0a, 0x1e, 0x6e, 0x75, 0x6c, 0x6c, 0x0a])
    var iterator = JSONTextSequence(Chunks(bytes: Array(data))).makeAsyncIterator()
    let first = try await iterator.next()
    let second = try await iterator.next()
    let end = try await iterator.next()
    try expect(first == .some(1) && second == .some(.null) && end == nil)
}
try await roundTrip()
print("DX-A text-sequences PASS")
```

**Boundary.** Choose RFC 7464 when a stream explicitly uses record separators; do not treat it as NDJSON. Malformed texts fail by default. Opt-in skip only recovers syntax, never quotas, cancellation or upstream failures.

## Expert

Keep source ownership, coverage, completion and cross-operation boundaries explicit.

### Certify the complete root array

Products: `JSON`, `JSONStreaming`. Imports: `JSON`, `JSONStreaming`.

Keep root-array element values provisional until the explicit document-completed event.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONStreaming

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }

struct Chunks: AsyncSequence, Sendable {
    typealias Element = JSONByteChunk
    struct Iterator: AsyncIteratorProtocol {
        var bytes: [UInt8]
        var offset = 0
        mutating func next() async -> JSONByteChunk? {
            guard offset < bytes.count else { return nil }
            defer { offset += 1 }
            return JSONByteChunk([bytes[offset]])
        }
    }
    let bytes: [UInt8]
    func makeAsyncIterator() -> Iterator { Iterator(bytes: bytes) }
}
func verifyDocument() async throws {
    var count: UInt64 = 0
    var complete = false
    for try await event in JSONTopLevelArraySequence(Chunks(bytes: Array("[1,null] ".utf8))) {
        switch event {
        case .element(let index, _):
            try expect(index == count)
            count += 1
        case .documentCompleted(let summary):
            try expect(summary.records == count)
            complete = true
        }
    }
    try expect(count == 2 && complete)
}
try await verifyDocument()
print("DX-A root-array-completion PASS")
```

**Boundary.** Whole-document acceptance requires closing syntax, trailing whitespace and EOF. For atomic external publication stage provisional data in caller-owned storage with its own capacity. A prefix is not a completed document.
