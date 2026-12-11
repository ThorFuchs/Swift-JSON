// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONInspection

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
let root = try JSON.parse(#"{"n":1,"note":null}"#)
let batch = JSONInspectionBatch(document: JSONDocument(root: root))
let result = try batch.optionalValues(at: [[.key("note")], [.key("absent")]])
try expect(result.result[0] == .some(.null) && result.result[1] == .none)
print("DX-A inspection-batch PASS")
