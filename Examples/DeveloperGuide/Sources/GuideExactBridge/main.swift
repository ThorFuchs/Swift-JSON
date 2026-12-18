// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSON
import JSONBridges

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
let graph: [String: Any] = ["id": UInt64(9_007_199_254_740_993), "done": false, "tags": ["a", NSNull()]]
let value = try JSON(foundationObject: graph)
try expect(value["id"] == 9_007_199_254_740_993 && value["done"] == false)
let back = try value.foundationObject() as? [String: Any]
try expect(back?["id"] as? UInt64 == 9_007_199_254_740_993)
print("DX-A exact-bridge PASS")
