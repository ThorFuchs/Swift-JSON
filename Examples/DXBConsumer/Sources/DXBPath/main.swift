// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONPath

let root = try JSON.parse(#"{"a":[null,9007199254740993]}"#)
let plan = try JSONPathCompiler().compile("$.a[0,0,1]")
let occurrences = try plan.evaluate(root)
let report = try plan.evaluateWithReport(root)
let old = try JSONPathEvaluator().evaluateWithReport(root, using: plan)
precondition(occurrences.map(\.normalizedPath) == ["$['a'][0]", "$['a'][0]", "$['a'][1]"])
precondition(report.statistics == old.statistics && report.result.map(\.value) == old.result.map(\.value))
print("DXB Path PASS")
