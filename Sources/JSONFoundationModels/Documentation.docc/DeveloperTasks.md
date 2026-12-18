# Developer tasks for JSONFoundationModels

Runnable public examples using the shipped 1.11.0 surface.

Choose the smallest operation first; each example is a complete executable,
not a fragment requiring a hidden fixture or an internal import. Explicit limits,
failure, coverage and ownership boundaries remain part of the owning contract.

## Control

Choose explicit limits, reports, plans, policies and evidence when they matter.

### Check a schema for guided generation

Products: `JSON`, `JSONFoundationModels`. Imports: `JSON`, `JSONFoundationModels`.

Prove that a JSON Schema only uses declarations that Foundation Models guided generation understands.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONFoundationModels

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
let recipe = try JSONParser().parse("""
{"type": "object", "properties": {"name": {"type": "string"}, "minutes": {"type": "integer", "minimum": 1}},
 "required": ["name"], "additionalProperties": false}
""")
try JSONGenerationSchemaProfile.check(recipe)
let open = try JSONParser().parse(#"{"type": "object", "properties": {}, "required": []}"#)
do { try JSONGenerationSchemaProfile.check(open); try expect(false) }
catch let failure as JSONGenerationFailure { try expect(failure.reason == .unsupportedSchema) }
print("DX-A generation-schema PASS")
```

**Boundary.** The profile check is bounded and platform-independent; converting to GenerationSchema and GeneratedContent needs the FoundationModels framework and rejects values the framework would change.
