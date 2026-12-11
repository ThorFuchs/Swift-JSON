// SPDX-License-Identifier: Apache-2.0
import JSON

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }

struct Reading: Codable, Equatable {
    let count: UInt64
    let label: String
}
let reading = Reading(count: 9_007_199_254_740_993, label: "sensor")
let bytes = try JSONWriter().encode(reading)
let decoded = try JSONParser().decode(Reading.self, from: bytes)
try expect(decoded == reading)
print("DX-A native-codable PASS")
