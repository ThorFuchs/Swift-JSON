# Developer tasks for JSONSchema

Runnable public examples using the shipped 1.11.0 surface.

Choose the smallest operation first; each example is a complete executable,
not a fragment requiring a hidden fixture or an internal import. Explicit limits,
failure, coverage and ownership boundaries remain part of the owning contract.

## Everyday

Start with the smallest public operation and a complete example.

### Compile a schema and validate instances

Products: `JSON`, `JSONSchema`. Imports: `JSON`, `JSONSchema`.

Compile an explicit schema document once and reuse the immutable plan for valid and invalid instances.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONSchema

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
let plan = try JSONSchemaCompiler().compile(JSONSchemaDocument(JSON.parse(#"{"type":"integer","minimum":0}"#)))
let valid = try JSONOperationReport.collecting { statistics in try JSONSchemaValidator().validate(42, against: plan, statistics: &statistics) }
let invalid = try JSONSchemaValidator().validateDetailed(-1, against: plan)
try expect(valid.result.isValid && !invalid.isValid)
print("DX-A schema-plan PASS")
```

**Boundary.** An ordinary invalid verdict is not a thrown error. Bad schema, unresolved references, limits and cancellation are operational failures; no ambient network fetch.

## Control

Choose explicit limits, reports, plans, policies and evidence when they matter.

### Compare Basic and Detailed diagnostics

Products: `JSON`, `JSONSchema`. Imports: `JSON`, `JSONSchema`.

Evaluate the same fixed instance in Basic and Detailed modes and separately materialize the captured outputs. Compare the verdict and compact Detailed byte count.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONSchema

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }

let schema = try JSONOperationReport.collecting { statistics in try JSONSchemaCompiler().compile(
    JSONParser().parse(#"{"properties":{"count":{"type":"number"}}}"#), statistics: &statistics) }.result
let instance = try JSON.parse(#"{"count":"bad"}"#)
let validator = JSONSchemaValidator(options: .init(output: .basic))
let basic = try validator.validate(instance, against: schema)
let basicOutput = try basic.output(.basic)
try expect(!basic.isValid && basicOutput.objectValue?["valid"] == .boolean(false))
let report = try JSONOperationReport.collecting { statistics in try validator.validateDetailed(instance, against: schema, statistics: &statistics) }
let output = try JSONOperationReport.collecting { statistics in try report.result.output(statistics: &statistics) }
let bytes = try JSONWriter().write(output.result)
try expect(!report.result.isValid && report.result.diagnosticsComplete)
try expect(output.result.objectValue?["valid"] == .boolean(false))
try expect(output.statistics[.outputBytes] == UInt64(bytes.count))
print("DX-A schema-details PASS")
```

**Boundary.** These are two independent evaluations for comparison, not a combined one-meter operation. Materialization never revalidates the instance. Best-effort capture may mark diagnostics incomplete without changing the verdict.
