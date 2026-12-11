# Developer tasks for JSONValueDSL

Runnable public examples using the shipped 1.11.0 surface.

Choose the smallest operation first; each example is a complete executable,
not a fragment requiring a hidden fixture or an internal import. Explicit limits,
failure, coverage and ownership boundaries remain part of the owning contract.

## Everyday

Start with the smallest public operation and a complete example.

### Author a typed JSON value

Products: `JSON`, `JSONValueDSL`. Imports: `JSON`, `JSONValueDSL`.

Use the opt-in value DSL for trusted application-authored content and retain a large exact integer.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONValueDSL

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
let value = try JSONValueDSL.object { Field("id", UInt64(9_007_199_254_740_993)) }
try expect(try value.read { try $0["id"].requiredInteger(as: UInt64.self) } == 9_007_199_254_740_993)
print("DX-A trusted-values PASS")
```

**Boundary.** The builder callback and staging are trusted caller work. Only finalization has the finite checked library ledger. Parse untrusted JSON through the strict codec instead.
