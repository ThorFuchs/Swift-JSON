// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONPath

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
let root = try JSON.parse(#"{"items":[{"n":12},{"n":8}]}"#)
let plan = try JSONPathCompiler().compile("$.items[0,0].n")
let result = try JSONOperationReport.collecting { statistics in try JSONPathEvaluator().evaluate(root, using: plan, statistics: &statistics) }
try expect(result.result.map(\.value) == [12, 12])
try expect(result.result.first?.location == [.key("items"), .index(0), .key("n")])
print("DX-A query-occurrences PASS")
