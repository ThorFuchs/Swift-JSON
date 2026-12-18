# Developer tasks for JSONPath

Runnable public examples using the shipped 1.11.0 surface.

Choose the smallest operation first; each example is a complete executable,
not a fragment requiring a hidden fixture or an internal import. Explicit limits,
failure, coverage and ownership boundaries remain part of the owning contract.

## Everyday

Start with the smallest public operation and a complete example.

### Find RFC 9535 query occurrences

Products: `JSON`, `JSONPath`. Imports: `JSON`, `JSONPath`.

Use the JSONPath compiler and evaluator for ordered matches with typed locations; repeated selectors can repeat a match.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONPath

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
let root = try JSON.parse(#"{"items":[{"n":12},{"n":8}]}"#)
let plan = try JSONPathCompiler().compile("$.items[0,0].n")
let result = try JSONOperationReport.collecting { statistics in try JSONPathEvaluator().evaluate(root, using: plan, statistics: &statistics) }
try expect(result.result.map(\.value) == [12, 12])
try expect(result.result.first?.location == [.key("items"), .index(0), .key("n")])
print("DX-A query-occurrences PASS")
```

**Boundary.** JSONPath is not a transformation language or a unique-key dictionary. A zero-match list is not JSON null. Compilation and evaluation have independent finite reports.
