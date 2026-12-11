// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONInspection

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }

let document = JSONDocument(root: try JSON.parse(#"{"items":[null,{"0":9007199254740993}]}"#))
let snapshot = try JSONStructuralSnapshotBuilder(document: document).build().result
let view = try JSONTreeProjection.build(snapshot: snapshot, rootOrdinal: 1).result
let children = try view.children(of: 1, maximumRecords: 2)
try expect(children.result == [2, 3])
let path = try view.location(for: 4).result
try expect(path == [.key("items"), .index(1), .key("0")])
let exact = try view.value(for: 4).result.numberValue!.integer(as: UInt64.self)
try expect(exact == 9_007_199_254_740_993)
print("DX-A inspection-projection PASS")
