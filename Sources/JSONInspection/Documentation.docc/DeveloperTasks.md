# Developer tasks for JSONInspection

Runnable public examples using the shipped 1.11.0 surface.

Choose the smallest operation first; each example is a complete executable,
not a fragment requiring a hidden fixture or an internal import. Explicit limits,
failure, coverage and ownership boundaries remain part of the owning contract.

## Control

Choose explicit limits, reports, plans, policies and evidence when they matter.

### Traverse one typed subtree

Products: `JSON`, `JSONInspection`. Imports: `JSON`, `JSONInspection`.

Collect a small subtree with a finite record cap and explicitly check complete traversal.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONInspection

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
let root = try JSON.parse(#"{"items":[1,null]}"#)
let walk = JSONTraversal(document: JSONDocument(root: root))
let result = try walk.collect(scope: .subtree(at: [.key("items")]), maximumRecords: 3)
try expect(result.result.nodes.count == 3 && result.result.summary.completion == .complete)
print("DX-A typed-traversal PASS")
```

**Boundary.** Use typed keys/indices, not dotted strings. A selected subtree, restricted traversal and whole-source admission are different coverage claims. Keep the report when completeness matters.

### Read a bounded batch of typed paths

Products: `JSON`, `JSONInspection`. Imports: `JSON`, `JSONInspection`.

Read two paths in one checked batch, distinguishing explicit null from absence.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONInspection

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
let root = try JSON.parse(#"{"n":1,"note":null}"#)
let batch = JSONInspectionBatch(document: JSONDocument(root: root))
let result = try batch.optionalValues(at: [[.key("note")], [.key("absent")]])
try expect(result.result[0] == .some(.null) && result.result[1] == .none)
print("DX-A inspection-batch PASS")
```

**Boundary.** A batch admits its whole captured source once. Other selection errors still throw. Requests and results are ordered; repeated requests remain repeated outputs.

### Observe rows without inferring a schema

Products: `JSON`, `JSONInspection`. Imports: `JSON`, `JSONInspection`.

Inspect exact row/column evidence and check both row coverage and restricted descendant traversal.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONInspection

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }

let source = try JSON.parse(#"[{"x":null},{"y":1}]"#)
let report = try JSONShapeInspector(document: JSONDocument(root: source)).inspectArray()
try expect(report.result.rowCoverage == .complete)
try expect(report.result.traversal.completion == .restricted)
try expect(report.result.firstSeenColumns[0].present == 1)
try expect(report.result.firstSeenColumns[0].explicitNull == 1)
try expect(report.result.firstSeenColumns[0].missing == 1)
print("DX-A inspection-shape PASS")
```

**Boundary.** A complete row population does not imply a complete traversal of descendants, schema validity or admission of a rectangular numeric matrix. Prefix sampling never certifies the suffix.

## Expert

Keep source ownership, coverage, completion and cross-operation boundaries explicit.

### Capture a snapshot and project a physical tree

Products: `JSON`, `JSONInspection`. Imports: `JSON`, `JSONInspection`.

Build complete source-attached structural metadata and select one checked physical tree interval.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONInspection

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }

let document = JSONDocument(root: try JSON.parse(#"{"items":[null,{"0":9007199254740993}]}"#))
let snapshot = try JSONStructuralSnapshotBuilder(document: document).build().result
let view = try JSONTreeProjection.build(snapshot: snapshot, rootOrdinal: 1).result
let children = try view.children(of: 1, maximumRecords: 2)
try expect(children.result == [2, 3])
let path = try view.location(for: 4).result
try expect(path == [.key("items"), .index(1), .key("0")])
let exact = try view.value(for: 4).result.numberValue!.integer(as: UInt64.self)
try expect(exact == 9_007_199_254_740_993)
print("DX-A inspection-projection PASS")
```

**Boundary.** Ordinals are local to the immutable captured snapshot. Projection and later value/location reads are separate reported operations. Replacement roots do not inherit stale source maps; use the exact set/matrix guides for those distinct admissions.

### Build a directed graph and traverse reachability

Products: `JSON`, `JSONInspection`. Imports: `JSON`, `JSONInspection`.

Declare the node/edge arrays and field roles explicitly and query a complete reachable component.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONInspection

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }

let document = JSONDocument(root: try JSON.parse(#"{"nodes":[{"id":"A"},{"id":"B"}],"edges":[{"from":"A","to":"B"},{"from":"B","to":"A"}]}"#))
let profile = JSONGraphProfile(nodesAt: [.key("nodes")], edgesAt: [.key("edges")], nodeIDKey: "id", edgeSourceKey: "from", edgeTargetKey: "to")
let graph = try JSONGraphProjection.build(document: document, profile: profile).result
let outgoing = try graph.outgoingEdges(of: 0).result
let reachable = try graph.breadthFirst(fromNode: 0).result
try expect(outgoing == [0] && reachable == [0, 1])
print("DX-A inspection-graph PASS")
```

**Boundary.** Duplicate IDs, dangling endpoints and duplicate directed pairs fail construction. BFS includes the start, not a proof of global connectivity. Later queries independently admit the complete source and use finite frontiers/results.

### Build and follow an immutable configured store

Products: `JSON`, `JSONInspection`. Imports: `Foundation`, `JSON`, `JSONInspection`.

Explicitly describe a record collection and reference field; look up the initial record and follow its complete reference closure.

```swift
// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSON
import JSONInspection

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }

let document = try JSONParser().parseDocument(Data(#"{"users":[{"id":"a","friend":{"collection":"users","id":"b"}},{"id":"b","friend":null}]}"#.utf8))
let profile = JSONStoreProfile(version: .v1, collectionsAt: [], collections: [
    .init(name: "users", recordsAt: [.key("users")], idKey: "id", referenceFields: [
        .init(key: "friend", presence: .required, nullable: true)])
], references: .strict(marker: .v1))
let store = try JSONStoreBuilder(document: document, profile: profile).build().result
if let first = try store.lookup(collection: "users", id: "a").result {
    let closure = try store.follow(from: first)
    let values = try store.values(at: closure.result).result
    try expect(values.count == 2)
    try expect(values[0].objectValue?["id"] == .string("a"))
    try expect(values[1].objectValue?["id"] == .string("b"))
} else { throw WitnessFailure() }
print("DX-A inspection-store PASS")
```

**Boundary.** No inferred IDs, persistence or network resolution. Store positions belong to one store instance. Construction, lookup, follow and batch are separate reports; rebuild after patch and obtain new positions.
