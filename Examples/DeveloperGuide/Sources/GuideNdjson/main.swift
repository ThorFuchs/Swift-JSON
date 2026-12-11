// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONStreaming

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
struct Chunks: AsyncSequence, Sendable {
    typealias Element = JSONByteChunk
    struct Iterator: AsyncIteratorProtocol {
        var bytes: [UInt8]
        var offset = 0
        mutating func next() async -> JSONByteChunk? {
            guard offset < bytes.count else { return nil }
            defer { offset += 1 }
            return JSONByteChunk([bytes[offset]])
        }
    }
    let bytes: [UInt8]
    func makeAsyncIterator() -> Iterator { Iterator(bytes: bytes) }
}
// Keep the non-Sendable iterator in one invocation-owned async scope.
func runStreamingWitness() async throws {
    var iterator = NDJSONValueSequence(Chunks(bytes: Array("1\nnull".utf8))).makeAsyncIterator()
    var values: [JSON] = []
    while let value = try await iterator.next() { values.append(value) }
    try expect(values == [1, .null])
    let terminal = try await iterator.next()
    try expect(terminal == nil)
    print("DX-A ndjson PASS")
}
try await runStreamingWitness()
