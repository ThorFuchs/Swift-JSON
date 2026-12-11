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
