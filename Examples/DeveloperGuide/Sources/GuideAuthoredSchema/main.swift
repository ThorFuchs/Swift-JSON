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
