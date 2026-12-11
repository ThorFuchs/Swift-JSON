// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONBridges

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
let n: UInt64 = 9_007_199_254_740_993
try expect(try UInt64(jsonNumber: n.jsonNumber()) == n)
print("DX-A exact-bridge PASS")
