# Developer tasks for JSON

Runnable public examples using the shipped 1.11.0 surface.

Choose the smallest operation first; each example is a complete executable,
not a fragment requiring a hidden fixture or an internal import. Explicit limits,
failure, coverage and ownership boundaries remain part of the owning contract.

## Everyday

Start with the smallest public operation and a complete example.

### Parse, read and write exact JSON

Products: `JSON`. Imports: `JSON`.

Parse one complete JSON value, read an integer larger than binary64 precision, distinguish explicit null from absence, and round-trip the value.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
let root = try JSON.parse(#"{"n":9007199254740993,"note":null}"#)
let n = try JSONOperationReport.collecting { statistics in try root.read(statistics: &statistics) { try $0["n"].requiredInteger(as: UInt64.self) } }
try expect(n.result == 9_007_199_254_740_993 && n.statistics[.workUnits] > 0)
try expect(root.presence(of: "note") == .null && root.presence(of: "missing") == .absent)
let text = try JSONWriter().writeString(root)
try expect(try JSON.parse(text) == root)
print("DX-A exact-read-write PASS")
```

**Boundary.** Strict syntax, duplicate decoded keys, invalid UTF-8 and trailing data are errors. Each separate parse, scoped read and write has its own finite budget. The report measures the read, not the entire example.

### Encode and decode a Swift model

Products: `JSON`. Imports: `JSON`.

Use the native writer and parser for Codable rather than projecting through Foundation JSON serialization.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }

struct Reading: Codable, Equatable {
    let count: UInt64
    let label: String
}
let reading = Reading(count: 9_007_199_254_740_993, label: "sensor")
let bytes = try JSONWriter().encode(reading)
let decoded = try JSONParser().decode(Reading.self, from: bytes)
try expect(decoded == reading)
print("DX-A native-codable PASS")
```

**Boundary.** Caller Codable work is outside the owned instruction budget. Native integer projection is checked; Float/Double and foreign coders have their own fidelity contracts.

### Resolve one value by Pointer

Products: `JSON`. Imports: `JSON`.

Use a separate RFC 6901 Pointer for a known path; escaped slash and tilde are literal key characters.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }

let root = try JSON.parse(#"{"a/b":{"~":42},"0":null}"#)
let pointer = try JSONPointer(parsing: "/a~1b/~0")
try expect(try root.value(at: pointer) == 42)
try expect(try root.value(at: JSONPointer(parsing: "/0")) == .null)
let keys = try JSONObject(members: [
    JSONMember("\u{e9}", value: 1),
    JSONMember("e\u{301}", value: 2)
])
try expect(keys.count == 2)
print("DX-A pointer-and-scalars PASS")
```

**Boundary.** Numeric tokens are keys on objects and strict indices on arrays. Pointer parsing and resolving are separate bounded operations. Swift String equality and JSON scalar identity are not interchangeable.

## Control

Choose explicit limits, reports, plans, policies and evidence when they matter.

### Distinguish syntax, resource and access failures

Products: `JSON`. Imports: `JSON`.

Use an explicit finite input-byte ceiling and classify a strict syntax failure without retaining rejected payloads.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
let bytes = Array("42".utf8)
var limits = JSONLimits.balanced
limits[.inputBytes] = UInt64(bytes.count)
try expect(try JSONParser(options: .init(limits: limits)).parse(bytes) == 42)
limits[.inputBytes] -= 1
do {
    _ = try JSONParser(options: .init(limits: limits)).parse(bytes)
    throw WitnessFailure()
} catch let failure as JSONFailure {
    try expect(failure.category == .resource)
    try expect(JSONDiagnostic(failure).failure == failure)
}
do {
    _ = try JSON.parse(#"{"x":1,"x":2}"#)
    throw WitnessFailure()
} catch let failure as JSONFailure {
    try expect(failure.code == .duplicateKey)
    try expect(JSONDiagnostic(failure).kind == .failure)
}
let root = try JSON.parse(#"{"n":"wrong"}"#)
do {
    _ = try root.read { try $0["n"].requiredInteger(as: Int.self) }
    throw WitnessFailure()
} catch let failure as JSONAccessFailure {
    try expect(failure.path == [.key("n")])
    try expect(JSONDiagnostic(failure).failure == failure.cause)
}
try expect(JSONDiagnostic(CancellationError()).kind == .cancellation)
try expect(JSONDiagnostic(WitnessFailure()).kind == .callerError)
print("DX-A bounded-errors PASS")
```

**Boundary.** JSONDiagnostic recognizes core failures, access causes and CancellationError; other product-specific errors retain their own typed contracts. The diagnostic is not a universal error adapter.
