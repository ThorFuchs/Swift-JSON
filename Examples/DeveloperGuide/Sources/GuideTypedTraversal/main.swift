// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONNavigation

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
let root = try JSON.parse(#"{"items":[1,null]}"#)
let walk = JSONTraversal(document: JSONDocument(root: root))
let result = try walk.collect(scope: .subtree(at: [.key("items")]), maximumRecords: 3)
try expect(result.result.nodes.count == 3 && result.result.summary.completion == .complete)
print("DX-A typed-traversal PASS")
