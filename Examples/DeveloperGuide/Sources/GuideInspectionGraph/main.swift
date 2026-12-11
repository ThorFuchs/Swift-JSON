// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONInspection

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }

let document = JSONDocument(root: try JSON.parse(#"{"nodes":[{"id":"A"},{"id":"B"}],"edges":[{"from":"A","to":"B"},{"from":"B","to":"A"}]}"#))
let profile = JSONGraphProfile(nodesAt: [.key("nodes")], edgesAt: [.key("edges")], nodeIDKey: "id", edgeSourceKey: "from", edgeTargetKey: "to")
let graph = try JSONGraphProjection.build(document: document, profile: profile).result
let outgoing = try graph.outgoingEdges(of: 0).result
let reachable = try graph.breadthFirst(fromNode: 0).result
try expect(outgoing == [0] && reachable == [0, 1])
print("DX-A inspection-graph PASS")
