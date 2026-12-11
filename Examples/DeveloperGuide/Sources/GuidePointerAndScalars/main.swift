// SPDX-License-Identifier: Apache-2.0
import JSON

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }

let root = try JSON.parse(#"{"a/b":{"~":42},"0":null}"#)
let pointer = try JSONPointer(parsing: "/a~1b/~0")
try expect(try root.value(at: pointer) == 42)
try expect(try root.value(at: JSONPointer(parsing: "/0")) == .null)
let keys = try JSONObject(members: [
    JSONMember("\u{e9}", value: 1),
    JSONMember("e\u{301}", value: 2)
])
try expect(keys.count == 2)
print("DX-A pointer-and-scalars PASS")
