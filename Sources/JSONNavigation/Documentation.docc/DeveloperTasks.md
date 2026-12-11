# Developer tasks for JSONNavigation

Runnable public examples using the shipped 1.11.0 surface.

Choose the smallest operation first; each example is a complete executable,
not a fragment requiring a hidden fixture or an internal import. Explicit limits,
failure, coverage and ownership boundaries remain part of the owning contract.

## Control

Choose explicit limits, reports, plans, policies and evidence when they matter.

### Traverse one typed subtree

Products: `JSON`, `JSONNavigation`. Imports: `JSON`, `JSONNavigation`.

Collect a small subtree with a finite record cap and explicitly check complete traversal.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONNavigation

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
let root = try JSON.parse(#"{"items":[1,null]}"#)
let walk = JSONTraversal(document: JSONDocument(root: root))
let result = try walk.collect(scope: .subtree(at: [.key("items")]), maximumRecords: 3)
try expect(result.result.nodes.count == 3 && result.result.summary.completion == .complete)
print("DX-A typed-traversal PASS")
```

**Boundary.** Use typed keys/indices, not dotted strings. A selected subtree, restricted traversal and whole-source admission are different coverage claims. Keep the report when completeness matters.
