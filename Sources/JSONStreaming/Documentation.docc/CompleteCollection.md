# Complete stream collection

Use a caller-selected finite count in addition to the existing streaming limits. The stream is exhausted and its final framing checked before a successful return. Already collected records remain charged. Use the existing pull APIs for incremental results, RFC 7464 recovery or located results.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONStreaming

struct Chunks: AsyncSequence, Sendable {
    typealias Element = JSONByteChunk
    let bytes: [UInt8]
    struct AsyncIterator: AsyncIteratorProtocol {
        var bytes: [UInt8]?
        mutating func next() async throws -> JSONByteChunk? {
            guard let value = bytes else { return nil }
            bytes = nil
            return JSONByteChunk(value)
        }
    }
    func makeAsyncIterator() -> AsyncIterator { AsyncIterator(bytes: bytes) }
}

func run() async throws {
    let records = try await NDJSONValueSequence(Chunks(bytes: Array("1\nnull".utf8)))
        .collectComplete(maximumCount: 2)
    let array = try await JSONTopLevelArraySequence(Chunks(bytes: Array("[1,null]".utf8)))
        .collectComplete(maximumCount: 2)
    precondition(records.result == [1, .null] && array.result == records.result)
    print("DXC03 Streaming PASS")
}
try await run()
```
