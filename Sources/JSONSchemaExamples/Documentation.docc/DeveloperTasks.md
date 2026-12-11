# Developer tasks for JSONSchemaExamples

Runnable public examples using the shipped 1.11.0 surface.

Choose the smallest operation first; each example is a complete executable,
not a fragment requiring a hidden fixture or an internal import. Explicit limits,
failure, coverage and ownership boundaries remain part of the owning contract.

## Control

Choose explicit limits, reports, plans, policies and evidence when they matter.

### Generate a certified schema example

Products: `JSON`, `JSONSchema`, `JSONSchemaExamples`. Imports: `JSON`, `JSONSchema`, `JSONSchemaExamples`.

Generate a deterministic candidate from an explicit schema and inspect the native certification result.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONSchema
import JSONSchemaExamples

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
let document = try JSONSchemaDocument(JSON.parse(#"{"type":"integer","minimum":9007199254740993}"#))
let generator = try JSONSchemaExampleGenerator(document: document)
let result = try generator.generate(seed: 42, profile: .minimal)
try expect(result.validation.isValid && result.validation.diagnosticsComplete)
try expect(result.value.numberValue == JSONNumber(parsing: "9007199254740993"))
print("DX-A certified-example PASS")
```

**Boundary.** The generator may refuse an unsupported or exhausted construction. A certified example is not a proof of schema satisfiability in general. Inspect completeness and retain explicit seed/profile.
