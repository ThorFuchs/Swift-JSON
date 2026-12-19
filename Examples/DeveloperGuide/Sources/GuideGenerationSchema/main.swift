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
