// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONSchema

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
let plan = try JSONSchemaCompiler().compile(JSONSchemaDocument(JSON.parse(#"{"type":"integer","minimum":0}"#)))
let valid = try JSONSchemaValidator().validateWithReport(42, against: plan)
let invalid = try JSONSchemaValidator().validateDetailed(-1, against: plan)
try expect(valid.result.isValid && !invalid.isValid)
print("DX-A schema-plan PASS")
