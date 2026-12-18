// SPDX-License-Identifier: Apache-2.0
import Testing
import Foundation
import JSON

private struct BIOItem: Codable, Equatable { var name: String; var count: Int }

@Test func parsesAnyByteCollection() throws {
    let text = #"[{"name":"a","count":1}]"#
    let framed = Array(("xx" + text + "yy").utf8)
    let slice = framed[2..<(framed.count - 2)]
    let expected = try JSONParser().parse(text)
    #expect(try JSONParser().parse(slice) == expected)
    #expect(try JSONParser().parse(text.utf8) == expected)
    var statistics = JSONOperationStatistics()
    #expect(try JSONParser().parse(slice, statistics: &statistics) == expected)
    #expect(statistics[.inputBytes] == UInt64(text.utf8.count))
    #expect(try JSON.decode([BIOItem].self, from: slice) == [BIOItem(name: "a", count: 1)])
    #expect(try JSON.Decoder().decode([BIOItem].self, from: Array(text.utf8)) == [BIOItem(name: "a", count: 1)])
    #expect(try JSONParser().decode([BIOItem].self, from: text.utf8) == [BIOItem(name: "a", count: 1)])
    #expect(throws: JSONFailure.self) { try JSONParser().parse(framed[0..<4]) }
}

@Test func appendsOutputToBuffers() throws {
    let items = [BIOItem(name: "a", count: 1)]
    var body = Array("data: ".utf8)
    try JSON.Encoder().encode(items, into: &body)
    #expect(String(decoding: body, as: UTF8.self) == #"data: [{"name":"a","count":1}]"#)

    var empty: [UInt8] = []
    try JSONWriter().write(["k": [1, 2]], into: &empty)
    #expect(String(decoding: empty, as: UTF8.self) == #"{"k":[1,2]}"#)
    try JSONWriter().encode(7, into: &empty)
    #expect(String(decoding: empty, as: UTF8.self) == #"{"k":[1,2]}7"#)

    var kept = Array("x".utf8)
    #expect(throws: EncodingError.self) { try JSON.Encoder().encode([Double.nan], into: &kept) }
    #expect(kept == Array("x".utf8))
}
