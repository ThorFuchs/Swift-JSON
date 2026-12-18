// SPDX-License-Identifier: Apache-2.0
import JSON

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
let root = try JSON.parse(#"{"n":9007199254740993,"note":null}"#)
let n = try JSONOperationReport.collecting { statistics in try root.read(statistics: &statistics) { try $0["n"].requiredInteger(as: UInt64.self) } }
try expect(n.result == 9_007_199_254_740_993 && n.statistics[.workUnits] > 0)
try expect(root.presence(of: "note") == .null && root.presence(of: "missing") == .absent)
let text = try JSONWriter().writeString(root)
try expect(try JSON.parse(text) == root)
print("DX-A exact-read-write PASS")
