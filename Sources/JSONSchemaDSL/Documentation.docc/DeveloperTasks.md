# Developer tasks for JSONSchemaDSL

Runnable public examples using the shipped 1.11.0 surface.

Choose the smallest operation first; each example is a complete executable,
not a fragment requiring a hidden fixture or an internal import. Explicit limits,
failure, coverage and ownership boundaries remain part of the owning contract.

## Control

Choose explicit limits, reports, plans, policies and evidence when they matter.

### Author and validate an explicit schema

Products: `JSON`, `JSONSchema`, `JSONSchemaDSL`. Imports: `JSON`, `JSONSchema`, `JSONSchemaDSL`.

Use the typed schema DSL to author a declaration and the normal compiler and validator to evaluate it.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONSchema
import JSONSchemaDSL

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
let schema = try JSONSchemaDSL.document { Schema.type(.integer) }
let plan = try JSONSchemaCompiler().compile(schema)
try expect(try plan.validate(1).isValid)
try expect(try !plan.validate(.string("no")).isValid)
print("DX-A authored-schema PASS")
```

**Boundary.** DSL staging is trusted caller work; a declaration is not a compiled plan. Finalization, compilation and evaluation retain their own finite authority and offline registry policy.
