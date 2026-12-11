// SPDX-License-Identifier: Apache-2.0
import JSON

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
let bytes = Array("42".utf8)
var limits = JSONLimits.balanced
limits[.inputBytes] = UInt64(bytes.count)
try expect(try JSONParser(options: .init(limits: limits)).parse(bytes) == 42)
limits[.inputBytes] -= 1
do {
    _ = try JSONParser(options: .init(limits: limits)).parse(bytes)
    throw WitnessFailure()
} catch let failure as JSONFailure {
    try expect(failure.category == .resource)
    try expect(JSONDiagnostic(failure).failure == failure)
}
do {
    _ = try JSON.parse(#"{"x":1,"x":2}"#)
    throw WitnessFailure()
} catch let failure as JSONFailure {
    try expect(failure.code == .duplicateKey)
    try expect(JSONDiagnostic(failure).kind == .failure)
}
let root = try JSON.parse(#"{"n":"wrong"}"#)
do {
    _ = try root.read { try $0["n"].requiredInteger(as: Int.self) }
    throw WitnessFailure()
} catch let failure as JSONAccessFailure {
    try expect(failure.path == [.key("n")])
    try expect(JSONDiagnostic(failure).failure == failure.cause)
}
try expect(JSONDiagnostic(CancellationError()).kind == .cancellation)
try expect(JSONDiagnostic(WitnessFailure()).kind == .callerError)
print("DX-A bounded-errors PASS")
