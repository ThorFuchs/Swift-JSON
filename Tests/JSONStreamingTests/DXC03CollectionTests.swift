// SPDX-License-Identifier: Apache-2.0
import Testing
import JSON
import JSONStreaming

@Test func dxWaveNDJSONCompleteOrderAndEmpty() async throws {
    let r = try await NDJSONValueSequence(Chunks("1\r\nnull\n9007199254740993")).collectComplete(maximumCount: 3)
    #expect(r.result == [1, .null, try JSON.parse("9007199254740993")])
    #expect(r.statistics[.totalRecords] == 3)
    let empty = try await NDJSONValueSequence(Chunks("")).collectComplete(maximumCount: 0)
    #expect(empty.result.isEmpty)
}

@Test func dxWaveNDJSONCompleteLimits() async throws {
    let source = Chunks("1\n2\n3\n")
    let r = try await NDJSONValueSequence(source).collectComplete(maximumCount: 3)
    do { _ = try await NDJSONValueSequence(source).collectComplete(maximumCount: 2); Issue.record("Expected result cap") }
    catch let failure as JSONFailure { #expect(failure.resource?.metric == .arrayItems && failure.resource?.limit == 2 && failure.resource?.attemptedUsage == 3) }
    var limits = JSONLimits.balanced
    limits[.retainedBytes] = r.statistics.peakLogicalRetainedBytes
    let bounded = try await NDJSONValueSequence(source, options: .init(limits: limits)).collectComplete(maximumCount: 3)
    #expect(bounded.result == r.result)
    limits[.retainedBytes] -= 1
    do { _ = try await NDJSONValueSequence(source, options: .init(limits: limits)).collectComplete(maximumCount: 3); Issue.record("Expected retained cap") }
    catch let failure as JSONFailure { #expect(failure.resource?.metric == .retainedBytes) }
    limits = .balanced; limits[.totalWorkUnits] = r.statistics[.totalWorkUnits] - 1
    do { _ = try await NDJSONValueSequence(source, options: .init(limits: limits)).collectComplete(maximumCount: 3); Issue.record("Expected lifetime work cap") }
    catch let failure as JSONFailure { #expect(failure.resource?.metric == .totalWorkUnits) }
}

@Test func dxWaveNDJSONMalformedTail() async throws {
    for input in ["1\n{", "1\n\n", "1\n2 trailing"] {
        do { _ = try await NDJSONValueSequence(Chunks(input)).collectComplete(maximumCount: 9); Issue.record("Malformed tail accepted") }
        catch let failure as JSONFailure { #expect(failure.category == .syntax) }
    }
}

@Test func dxWaveRootArrayCompleteAndTail() async throws {
    let r = try await JSONTopLevelArraySequence(Chunks("[1,null,{\"x\":[2]}] \n")).collectComplete(maximumCount: 3)
    #expect(r.result == [1, .null, try JSON.parse(#"{"x":[2]}"#)])
    #expect(r.statistics[.totalRecords] == 3)
    let empty = try await JSONTopLevelArraySequence(Chunks("[]")).collectComplete(maximumCount: 0)
    #expect(empty.result.isEmpty)
    for input in ["[1,2", "[1,2] trailing", "{}"] {
        do { _ = try await JSONTopLevelArraySequence(Chunks(input)).collectComplete(maximumCount: 9); Issue.record("Invalid root/EOF accepted") }
        catch let failure as JSONFailure { #expect(failure.category == .syntax) }
    }
}

@Test func dxWaveRootArrayCompleteLimits() async throws {
    let source = Chunks("[1,2,3]")
    let r = try await JSONTopLevelArraySequence(source).collectComplete(maximumCount: 3)
    do { _ = try await JSONTopLevelArraySequence(source).collectComplete(maximumCount: 2); Issue.record("Expected count cap") }
    catch let failure as JSONFailure { #expect(failure.resource?.metric == .arrayItems && failure.resource?.attemptedUsage == 3) }
    var limits = JSONLimits.balanced; limits[.retainedBytes] = r.statistics.peakLogicalRetainedBytes
    let bounded = try await JSONTopLevelArraySequence(source, options: .init(limits: limits)).collectComplete(maximumCount: 3)
    #expect(bounded.result == [1,2,3])
    limits[.retainedBytes] -= 1
    do { _ = try await JSONTopLevelArraySequence(source, options: .init(limits: limits)).collectComplete(maximumCount: 3); Issue.record("Expected retained cap") }
    catch let failure as JSONFailure { #expect(failure.resource?.metric == .retainedBytes) }
}

private struct DXWaveCancellingSource: AsyncSequence, Sendable {
    typealias Element = JSONByteChunk
    func makeAsyncIterator() -> Iterator { Iterator() }
    struct Iterator: AsyncIteratorProtocol {
        var calls = 0
        mutating func next() async throws -> JSONByteChunk? {
            calls += 1
            if calls == 1 { return JSONByteChunk(Array("1\n".utf8)) }
            withUnsafeCurrentTask { $0?.cancel() }
            return JSONByteChunk(Array("2\n".utf8))
        }
    }
}

@Test func dxWaveNDJSONActiveCancellation() async throws {
    let task = Task { try await NDJSONValueSequence(DXWaveCancellingSource()).collectComplete(maximumCount: 3) }
    do { _ = try await task.value; Issue.record("Cancellation must not return prefix") }
    catch let cancellation as JSONFailure where cancellation.isCancellation {}
}

@Test func dxWaveSharedStreamingCollectors() async throws {
    let sequence = NDJSONValueSequence(Chunks("1\nnull\n2"))
    let results = try await withThrowingTaskGroup(of: [JSON].self) { group in
        for _ in 0..<4 { group.addTask { try await sequence.collectComplete(maximumCount: 3).result } }
        var result: [[JSON]] = []
        for try await value in group { result.append(value) }
        return result
    }
    #expect(results.count == 4 && results.allSatisfy { $0 == [1, .null, 2] })
}
