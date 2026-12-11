// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONSchema

let compiler = JSONSchemaCompiler()
let legacy = compiler.compile // compile(_:registry:) must remain uniquely inferable externally
let raw = try JSON.parse(#"{"type":"integer"}"#)
let oldPlan = try legacy(JSONSchemaDocument(raw), .empty)
let plan = try compiler.compileRaw(raw)
let basic = try plan.validateWithReport("not integer")
let detail = try plan.validateDetailed("not integer")
let detailReport = try plan.validateDetailedWithReport("not integer")
let oldBasic = try oldPlan.validate("not integer")
let oldOutput = try oldBasic.output()
let newOutput = try basic.result.output()
let detailedOutput = try detail.output()
let reportedOutput = try detailReport.result.output()
precondition(!basic.result.isValid && oldOutput == newOutput)
precondition(!detail.isValid && detailedOutput == reportedOutput)
print("DXB Schema PASS")
