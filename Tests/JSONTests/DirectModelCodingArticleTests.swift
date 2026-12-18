// SPDX-License-Identifier: Apache-2.0
import Testing
import Foundation
import JSON

// The hand-written conformance from the DirectModelCoding article, verbatim, so the
// guide stays compilable public-API code.
private struct Point { var x: Double; var y: Double? }

extension Point: JSONDecodable, JSONEncodable {
    static let fields = JSONFieldTable(["x", "y"])

    static func decode(from reader: inout JSONReader) throws -> Point {
        var x: Double?, y: Double?
        var object = try reader.beginObject()
        while let field = try reader.nextField(in: fields, &object) {
            switch field {
            case 0: x = try reader.decode(Double.self)
            case 1: y = try reader.decodeNil() ? nil : reader.decode(Double.self)
            default: try reader.skipValue()
            }
        }
        guard let x else { throw reader.missingField(0, in: fields) }
        return Point(x: x, y: y)
    }

    func encode(to emitter: inout JSONEmitter) throws {
        try emitter.beginObject()
        try emitter.writeKey(0, in: Self.fields); try emitter.encode(x)
        if let y { try emitter.writeKey(1, in: Self.fields); try emitter.encode(y) }
        try emitter.endObject()
    }
}

@Test func directModelCodingArticleExampleRoundTrips() throws {
    let parser = JSONParser()
    let full = try parser.decode(Point.self, from: Data(#"{"y":2.5,"z":[true],"x":1}"#.utf8))
    #expect(full.x == 1 && full.y == 2.5)
    let nullY = try parser.decode(Point.self, from: Data(#"{"x":-0.5,"y":null}"#.utf8))
    #expect(nullY.x == -0.5 && nullY.y == nil)
    #expect(String(decoding: try JSONWriter().encode(full), as: UTF8.self) == #"{"x":1,"y":2.5}"#)
    #expect(String(decoding: try JSONWriter().encode(nullY), as: UTF8.self) == #"{"x":-0.5}"#)

    #expect(throws: DecodingError.self) { try parser.decode(Point.self, from: Data(#"{"y":1}"#.utf8)) }
    #expect(throws: JSONFailure.self) { try parser.decode(Point.self, from: Data(#"{"x":1,"x":2}"#.utf8)) }
    var reject = JSONCodingOptions()
    reject.unknownMembers = .reject
    #expect(throws: DecodingError.self) {
        try parser.decode(Point.self, from: Data(#"{"x":1,"z":0}"#.utf8), coding: reject)
    }
}
