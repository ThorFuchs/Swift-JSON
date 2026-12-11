// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONPatch

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
let root = try JSON.parse(#"{"n":1}"#)
let patch = try JSONPatch(json: JSON.parse(#"[{"op":"replace","path":"/n","value":2}]"#))
try expect(try patch.applying(to: root) == .document(JSON.parse(#"{"n":2}"#)))
let remove = try JSONPatch(json: JSON.parse(#"[{"op":"remove","path":""}]"#))
try expect(try remove.applying(to: root) == .removed)
print("DX-A patch-root PASS")
