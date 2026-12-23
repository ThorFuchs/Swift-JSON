// SPDX-License-Identifier: Apache-2.0
import Testing
import JSON
import JSONStreaming

/// The values before the end or the failure, and the failure.
private func collect<S: AsyncSequence>(_ sequence: S) async -> (count: Int, failure: JSONFailure?) {
    var count = 0
    do { for try await _ in sequence { count += 1 }; return (count, nil) }
    catch { return (count, error as? JSONFailure) }
}

@Test func streamsHoldEveryRecordToTheProfile() async {
    let values = await collect(JSONValueSequence(Chunks("1 [0.1] 9007199254740993 2"),
                                                 options: .init(framing: .whitespaceSeparatedValues, interoperability: .iJSON)))
    #expect(values.count == 2 && values.failure?.code == .numberBeyondBinary64 && values.failure?.location?.byteOffset == 8)
    let elements = await collect(JSONTopLevelArraySequence(Chunks("[1,\"\u{FFFF}\"]"), options: .init(interoperability: .iJSON)))
    #expect(elements.failure?.code == .noncharacter)
    let lines = await collect(NDJSONValueSequence(Chunks("1\n{\"a\":1e400}\n"), options: .init(interoperability: .iJSON)))
    #expect(lines.count == 1 && lines.failure?.code == .numberBeyondBinary64)
    #expect(lines.failure?.location?.record == 2 && lines.failure?.location?.byteOffset == 7)
    // The default accepts all of them.
    #expect(await collect(NDJSONValueSequence(Chunks("1\n{\"a\":1e400}\n"))).count == 2)
}

@Test func textSequencesDoNotSkipRefusedTexts() async {
    var options = JSONTextSequenceOptions(malformedTexts: .skip)
    options.interoperability = .iJSON
    let result = await collect(JSONTextSequence(Chunks("\u{1E}[1]\n\u{1E}[\n\u{1E}[1e400]\n\u{1E}[2]\n"), options: options))
    #expect(result.count == 1 && result.failure?.category == .interoperability && result.failure?.location?.record == 3)
}
