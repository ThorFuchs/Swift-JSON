// SPDX-License-Identifier: Apache-2.0
import Foundation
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
func roundTrip() async throws {
    let data = try JSONTextSequenceWriter().encode([1, .null])
    try expect(Array(data) == [0x1e, 0x31, 0x0a, 0x1e, 0x6e, 0x75, 0x6c, 0x6c, 0x0a])
    var iterator = JSONTextSequence(Chunks(bytes: Array(data))).makeAsyncIterator()
    let first = try await iterator.next()
    let second = try await iterator.next()
    let end = try await iterator.next()
    try expect(first == .some(1) && second == .some(.null) && end == nil)
}
try await roundTrip()
print("DX-A text-sequences PASS")
