# Developer tasks for JSONPatch

Runnable public examples using the shipped 1.11.0 surface.

Choose the smallest operation first; each example is a complete executable,
not a fragment requiring a hidden fixture or an internal import. Explicit limits,
failure, coverage and ownership boundaries remain part of the owning contract.

## Everyday

Start with the smallest public operation and a complete example.

### Apply a transactional patch

Products: `JSON`, `JSONPatch`. Imports: `JSON`, `JSONPatch`.

Apply an RFC 6902 replacement and observe the distinct removed-root result.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONPatch

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
let root = try JSON.parse(#"{"n":1}"#)
let patch = try JSONPatch(json: JSON.parse(#"[{"op":"replace","path":"/n","value":2}]"#))
try expect(try patch.applying(to: root) == .document(JSON.parse(#"{"n":2}"#)))
let remove = try JSONPatch(json: JSON.parse(#"[{"op":"remove","path":""}]"#))
try expect(try remove.applying(to: root) == .removed)
print("DX-A patch-root PASS")
```

**Boundary.** A removed root is not a document containing JSON null. A failed operation does not publish an intermediate patched value. Merge Patch has its own RFC 7396 semantics.
