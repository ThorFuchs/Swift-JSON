// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONStreaming
import Testing

private func patch121ExpectFailure<S: AsyncSequence>(_ sequence: S, offset: UInt64, record: UInt64? = nil) async throws {
    var iterator = sequence.makeAsyncIterator()
    do {
        while let _ = try await iterator.next() {}
        Issue.record("Malformed number accepted")
    } catch let failure as JSONFailure {
        #expect(failure.category == .syntax && failure.code == .invalidNumber && failure.resource == nil)
        #expect(failure.location?.byteOffset == offset && failure.location?.record == record)
    }
    let afterFailure = try await iterator.next()
    #expect(afterFailure == nil)
}

@Test func patch121StreamingNumberLocations() async throws {
    let text = "[\"é\",01]"
    // Absolute byte offset survives arbitrary chunk boundaries and record resets.
    for split in [nil] + (0...text.utf8.count).map(Optional.some) {
        let source = Chunks(text, split: split)
        try await patch121ExpectFailure(JSONEventSequence(source), offset: 6)
        try await patch121ExpectFailure(JSONValueSequence(source), offset: 6)
        try await patch121ExpectFailure(JSONTopLevelArraySequence(source), offset: 6)
        try await patch121ExpectFailure(JSONLocatedTopLevelArraySequence(source), offset: 6)
    }
    try await patch121ExpectFailure(JSONValueSequence(Chunks("0 01"), options: .init(framing: .whitespaceSeparatedValues)), offset: 2)
    try await patch121ExpectFailure(NDJSONValueSequence(Chunks("0\r\n{\"a\":01}\n")), offset: 8, record: 2)
    try await patch121ExpectFailure(JSONTextSequence(Chunks("\u{1e}0\n\u{1e}{\"a\":01}\n")), offset: 9, record: 2)
}

@Test func patch121SeparatedScalarEOFCompletion() async throws {
    let options = JSONStreamingOptions(framing: .whitespaceSeparatedValues)
    for (text, expected): (String, [JSON]) in [("0 2", [0, 2]), ("0 -2.5", [0, try JSON.parse("-2.5")]), ("0 \t\r\n", [0])] {
        for split in [nil] + (0...text.utf8.count).map(Optional.some) {
            let source = Chunks(text, split: split)
            var values: [JSON] = []
            for try await value in JSONValueSequence(source, options: options) { values.append(value) }
            #expect(values == expected, "\(text) split=\(String(describing: split))")
            var completed: UInt64 = 0
            for try await event in JSONEventSequence(source, options: options) {
                if case .recordCompleted(let summary) = event { completed = summary.records }
            }
            #expect(completed == UInt64(expected.count))
        }
    }
    for text in ["0 t", "0 \"", "0 \"abc", "0 nu"] {
        var iterator = JSONValueSequence(Chunks(text), options: options).makeAsyncIterator()
        #expect(try await iterator.next() == 0)
        do { _ = try await iterator.next(); Issue.record("Incomplete final scalar discarded: \(text)") }
        catch let failure as JSONFailure {
            #expect(failure.code == .unexpectedEOF && failure.location?.byteOffset == UInt64(text.utf8.count))
        }
        #expect(try await iterator.next() == nil)
    }
}
