// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONInspection

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }

let source = try JSON.parse(#"[{"x":null},{"y":1}]"#)
let report = try JSONShapeInspector(document: JSONDocument(root: source)).inspectArray()
try expect(report.result.rowCoverage == .complete)
try expect(report.result.traversal.completion == .restricted)
try expect(report.result.firstSeenColumns[0].present == 1)
try expect(report.result.firstSeenColumns[0].explicitNull == 1)
try expect(report.result.firstSeenColumns[0].missing == 1)
print("DX-A inspection-shape PASS")
