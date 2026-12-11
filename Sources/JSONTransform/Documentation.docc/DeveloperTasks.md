# Developer tasks for JSONTransform

Runnable public examples using the shipped 1.11.0 surface.

Choose the smallest operation first; each example is a complete executable,
not a fragment requiring a hidden fixture or an internal import. Explicit limits,
failure, coverage and ownership boundaries remain part of the owning contract.

## Control

Choose explicit limits, reports, plans, policies and evidence when they matter.

### Transform values into ordered output

Products: `JSON`, `JSONTransform`. Imports: `JSON`, `JSONTransform`.

Compile the Transform dialect and pull the fixed two-value result in a guarded scope.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONTransform

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
let program = try JSONTransformProgram.compile(".[] | .amount")
let input = try JSON.parse(#"[{"amount":1},{"amount":2}]"#)
let output = try program.withExecution(input: input) { execution in
    var values: [JSON] = []
    while let next = try execution.next() { values.append(next.value) }
    return values
}
try expect(output.result == [1, 2])
print("DX-A transform-output PASS")
```

**Boundary.** The CLI query command uses Transform, not RFC 9535. JSON null is a value; nil marks EOF. Caller collection is not an owned retained-result bound. Drain to EOF when complete output is required; operational failures stay terminal.
