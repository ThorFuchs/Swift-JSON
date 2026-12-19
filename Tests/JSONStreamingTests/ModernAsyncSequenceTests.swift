// SPDX-License-Identifier: Apache-2.0
import Testing
import Foundation
import JSON
import JSONStreaming

private struct MASEvent: Codable, Equatable { var id: Int; var kind: String }

/// A source yielding the given blocks, like a server body or `URLSession.AsyncBytes`.
private struct MASSource<Block: Sendable>: AsyncSequence, Sendable {
    let blocks: [Block]
    struct AsyncIterator: AsyncIteratorProtocol {
        var rest: ArraySlice<Block>
        mutating func next() async throws -> Block? { rest.popFirst() }
    }
    func makeAsyncIterator() -> AsyncIterator { .init(rest: blocks[...]) }
}

private let ndjson = "{\"id\":1,\"kind\":\"a\"}\n{\"id\":2,\"kind\":\"b\"}\n"

@Test func streamsFromAnyByteBlocks() async throws {
    let expected = [MASEvent(id: 1, kind: "a"), MASEvent(id: 2, kind: "b")]
    let bytes = Array(ndjson.utf8)
    var fromBytes: [MASEvent] = []
    for try await event in NDJSONValueSequence(MASSource(blocks: bytes)).decoded(as: MASEvent.self) { fromBytes.append(event) }
    #expect(fromBytes == expected)
    var fromArrays: [MASEvent] = []
    for try await event in NDJSONValueSequence(MASSource(blocks: [Array(bytes[..<7]), Array(bytes[7...])])).decoded(as: MASEvent.self) { fromArrays.append(event) }
    #expect(fromArrays == expected)
    var fromData: [JSON] = []
    for try await value in JSONTopLevelArraySequence(MASSource(blocks: [Data("[1,".utf8), Data("2]".utf8)])).elements { fromData.append(value) }
    #expect(fromData == [1, 2])
    var models: [MASEvent] = []
    let array = "[" + ndjson.split(separator: "\n").joined(separator: ",") + "]"
    for try await event in JSONTopLevelArraySequence(MASSource(blocks: [Array(array.utf8)])).elements.decoded(as: MASEvent.self) { models.append(event) }
    #expect(models == expected)
    var fromSlices = 0
    for try await _ in JSONEventSequence(MASSource(blocks: [bytes[0..<5], bytes[5..<20]])) { fromSlices += 1 }
    #expect(fromSlices > 0)
}

@MainActor @Test func iteratesOnTheCallersActor() async throws {
    var iterator = NDJSONValueSequence(MASSource(blocks: [Array(ndjson.utf8)])).decoded(as: MASEvent.self).makeAsyncIterator()
    let first = try await iterator.next(isolation: MainActor.shared)
    #expect(first == MASEvent(id: 1, kind: "a"))
    MainActor.assertIsolated()
}

@Test func decodingErrorsEndTheIteration() async throws {
    let source = MASSource(blocks: [Array("{\"id\":\"x\",\"kind\":\"a\"}\n".utf8)])
    await #expect(throws: DecodingError.self) {
        for try await _ in NDJSONValueSequence(source).decoded(as: MASEvent.self) {}
    }
}

@Test func writerChunksMatchTheSinkWriter() async throws {
    let value: JSON = ["items": .array((0..<100).map { .number(JSONNumber(integer: $0)) })]
    let writer = JSONAsyncWriter(chunkSize: 64)
    var pulled: [[UInt8]] = []
    for try await chunk in writer.chunks(of: value) { pulled.append(chunk) }
    let collected = Collected()
    try await writer.write(value) { await collected.add($0.bytes) }
    #expect(pulled == (await collected.chunks))
    #expect(pulled.allSatisfy { $0.count <= 64 })
    #expect(pulled.flatMap { $0 } == Array(try JSONWriter().write(value)))
    await #expect(throws: JSONFailure.self) {
        for try await _ in JSONAsyncWriter(chunkSize: 0).chunks(of: value) {}
    }
}

private actor Collected {
    var chunks: [[UInt8]] = []
    func add(_ chunk: [UInt8]) { chunks.append(chunk) }
}
