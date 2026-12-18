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
