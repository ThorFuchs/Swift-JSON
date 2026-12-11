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
func verifyDocument() async throws {
    var count: UInt64 = 0
    var complete = false
    for try await event in JSONTopLevelArraySequence(Chunks(bytes: Array("[1,null] ".utf8))) {
        switch event {
        case .element(let index, _):
            try expect(index == count)
            count += 1
        case .documentCompleted(let summary):
            try expect(summary.records == count)
            complete = true
        }
    }
    try expect(count == 2 && complete)
}
try await verifyDocument()
print("DX-A root-array-completion PASS")
