// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONValueDSL

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
let value = try JSONValueDSL.object { Field("id", UInt64(9_007_199_254_740_993)) }
try expect(try value.read { try $0["id"].requiredInteger(as: UInt64.self) } == 9_007_199_254_740_993)
print("DX-A trusted-values PASS")
