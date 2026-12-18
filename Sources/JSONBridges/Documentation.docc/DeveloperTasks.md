# Developer tasks for JSONBridges

Runnable public examples using the shipped 1.11.0 surface.

Choose the smallest operation first; each example is a complete executable,
not a fragment requiring a hidden fixture or an internal import. Explicit limits,
failure, coverage and ownership boundaries remain part of the owning contract.

## Control

Choose explicit limits, reports, plans, policies and evidence when they matter.

### Bridge Foundation object graphs

Products: `JSON`, `JSONBridges`. Imports: `Foundation`, `JSON`, `JSONBridges`.

Convert JSONSerialization-style Any graphs to exact JSON values and back.

```swift
// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSON
import JSONBridges

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
let graph: [String: Any] = ["id": UInt64(9_007_199_254_740_993), "done": false, "tags": ["a", NSNull()]]
let value = try JSON(foundationObject: graph)
try expect(value["id"] == 9_007_199_254_740_993 && value["done"] == false)
let back = try value.foundationObject() as? [String: Any]
try expect(back?["id"] as? UInt64 == 9_007_199_254_740_993)
print("DX-A exact-bridge PASS")
```

**Boundary.** Dictionaries have no order, so members are sorted by key; unsupported values throw instead of being dropped, and numbers keep exact integers beyond Double precision.
