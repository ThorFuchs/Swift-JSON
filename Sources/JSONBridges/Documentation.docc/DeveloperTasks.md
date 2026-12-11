# Developer tasks for JSONBridges

Runnable public examples using the shipped 1.11.0 surface.

Choose the smallest operation first; each example is a complete executable,
not a fragment requiring a hidden fixture or an internal import. Explicit limits,
failure, coverage and ownership boundaries remain part of the owning contract.

## Control

Choose explicit limits, reports, plans, policies and evidence when they matter.

### Bridge a trusted exact integer

Products: `JSON`, `JSONBridges`. Imports: `JSON`, `JSONBridges`.

Opt in to native integer conversion without a binary floating-point detour.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONBridges

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
let n: UInt64 = 9_007_199_254_740_993
try expect(try UInt64(jsonNumber: n.jsonNumber()) == n)
print("DX-A exact-bridge PASS")
```

**Boundary.** Trusted integer construction is unmetered; bounded parsing/admission is separate. Use explicit exact/rounded policies for floating projection, and treat Foundation Decimal as a separate representability boundary.
