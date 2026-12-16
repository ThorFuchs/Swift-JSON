// SPDX-License-Identifier: Apache-2.0
import Testing
import JSON
import JSONStreaming

@Test func jsoncStreamsValuesAndArrayElementsAcrossEveryChunkSplit() async throws {
    let options = JSONStreamingOptions(framing: .whitespaceSeparatedValues, syntax: .jsonc)
    let single = JSONStreamingOptions(syntax: .jsonc)
    let records = "// header\n1 /* a */ {\"b\": [2,],} // c\n\"//s\"/**/3 // end"
    let expected: [JSON] = [1, try JSONParser().parse(#"{"b":[2]}"#), "//s", 3]
    for split in 0...records.utf8.count {
        var values: [JSON] = []
        for try await value in JSONValueSequence(Chunks(records, split: split), options: options) { values.append(value) }
        #expect(values == expected, "split \(split)")
    }
    let array = "/* rows */ [ {\"id\": 1,}, // first\n {\"id\": 2}, ] // done"
    for split in 0...array.utf8.count {
        var ids: [JSON] = []
        for try await event in JSONTopLevelArraySequence(Chunks(array, split: split), options: single) {
            if case .element(_, let value) = event { ids.append(value) }
        }
        #expect(ids == [try JSONParser().parse(#"{"id":1}"#), try JSONParser().parse(#"{"id":2}"#)], "split \(split)")
    }
}

@Test func jsoncStreamingRejectsOpenCommentsAndStaysStrictByDefault() async throws {
    do {
        for try await _ in JSONValueSequence(Chunks("1 /* open"), options: .init(syntax: .jsonc)) {}
        Issue.record("Unterminated comment accepted")
    } catch let failure as JSONFailure {
        #expect(failure.code == .unterminatedComment && failure.location?.byteOffset == 2)
    }
    do {
        for try await _ in JSONValueSequence(Chunks("1 // c")) {}
        Issue.record("Strict stream accepted a comment")
    } catch let failure as JSONFailure { #expect(failure.code == .invalidSyntax) }
}
