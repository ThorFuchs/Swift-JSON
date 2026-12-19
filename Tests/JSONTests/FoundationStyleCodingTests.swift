// SPDX-License-Identifier: Apache-2.0
import Testing
import Foundation
@testable import JSON

private struct FSProfile: Codable, Equatable {
    var imageURL: String
    var userID: Int
    var displayName: String
}

private struct FSTagged: Codable, Equatable {
    var tagName: String
    var counts: [String: Int]
    var nested: [[String: Int]]
}

// The shape `@JSONCodable` generates, written out.
private struct FSStamp: Codable, Equatable, JSONDecodable, JSONEncodable {
    var at: Date
    var blob: Data
    var ratio: Double
    static let fields = JSONFieldTable(["at", "blob", "ratio"])
    static func decode(from reader: inout JSONReader) throws -> FSStamp {
        var at: Date?, blob: Data?, ratio: Double?
        var object = try reader.beginObject()
        while let field = try reader.nextField(in: fields, &object) {
            switch field {
            case 0: at = try reader.decode(Date.self)
            case 1: blob = try reader.decode(Data.self)
            case 2: ratio = try reader.decode(Double.self)
            default: try reader.skipValue()
            }
        }
        guard let at else { throw reader.missingField(0, in: fields) }
        guard let blob else { throw reader.missingField(1, in: fields) }
        guard let ratio else { throw reader.missingField(2, in: fields) }
        return FSStamp(at: at, blob: blob, ratio: ratio)
    }
    func encode(to emitter: inout JSONEmitter) throws {
        try emitter.beginObject()
        try emitter.writeKey("at"); try emitter.encode(at)
        try emitter.writeKey("blob"); try emitter.encode(blob)
        try emitter.writeKey("ratio"); try emitter.encodeFloatingPoint(ratio)
        try emitter.endObject()
    }
}

/// Codable-only entry points, so models that are also direct use the Codable path.
private func codableEncode<T: Encodable>(_ value: T, coding: JSONCodingOptions) throws -> Data {
    try JSON.Encoder(coding: coding).encode(value)
}
private func codableDecode<T: Decodable>(_ type: T.Type, from data: Data, coding: JSONCodingOptions) throws -> T {
    try JSON.Decoder(coding: coding).decode(type, from: data)
}

@Test func snakeCaseNamesMatchFoundation() throws {
    let names = ["imageURL", "myID", "simple", "aBCDe", "_leading", "trailing_", "URLValue",
                 "already_snake", "x", "HTTPServer2Name", "camelCaseWords", ""]
    let dictionary = Dictionary(uniqueKeysWithValues: names.enumerated().map { ($1, $0) })
    let foundation = Foundation.JSONEncoder()
    foundation.keyEncodingStrategy = .convertToSnakeCase
    foundation.outputFormatting = .sortedKeys
    var ours = JSON.Encoder(outputFormatting: .sortedKeys)
    ours.keyEncodingStrategy = .convertToSnakeCase
    let expected = try Foundation.JSONDecoder().decode([String: Int].self, from: foundation.encode(dictionary))
    let actual = try JSON.decode([String: Int].self, from: ours.encode(dictionary))
    #expect(actual == expected)

    let snake = ["image_url", "my_id", "a__b", "_private_value_", "plain", "__", "HTTP_server"]
    let input = try JSON.encode(Dictionary(uniqueKeysWithValues: snake.enumerated().map { ($1, $0) }))
    let fromSnake = Foundation.JSONDecoder()
    fromSnake.keyDecodingStrategy = .convertFromSnakeCase
    var decoder = JSON.Decoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    #expect(try decoder.decode([String: Int].self, from: input) == fromSnake.decode([String: Int].self, from: input))
}

@Test func snakeCaseModelsRoundTrip() throws {
    let profile = FSProfile(imageURL: "https://example.com/a.png", userID: 7, displayName: "Ada")
    var encoder = JSON.Encoder(outputFormatting: .sortedKeys)
    encoder.keyEncodingStrategy = .convertToSnakeCase
    let data = try encoder.encode(profile)
    #expect(String(decoding: data, as: UTF8.self) == #"{"display_name":"Ada","image_url":"https://example.com/a.png","user_id":7}"#)
    var decoder = JSON.Decoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    // Foundation cannot read `image_url` back into `imageURL`; lookup by the encoded name can.
    #expect(try decoder.decode(FSProfile.self, from: data) == profile)
    #expect(throws: DecodingError.self) { try JSON.decode(FSProfile.self, from: data) }

    let upper = JSONCodingOptions(keyStrategy: .custom(encode: { $0.uppercased() }, decode: { $0.lowercased() }))
    let shouted = try JSON.encode(FSTagged(tagName: "a", counts: ["someKey": 1], nested: [["innerName": 2]]), coding: upper)
    // As in Foundation, string-keyed dictionaries keep their keys; model members convert.
    #expect(String(decoding: shouted, as: UTF8.self) == #"{"TAGNAME":"a","COUNTS":{"someKey":1},"NESTED":[{"innerName":2}]}"#)
    #expect(try JSON.decode(FSTagged.self, from: shouted, coding: upper).counts == ["someKey": 1])
    let foundation = Foundation.JSONEncoder()
    foundation.keyEncodingStrategy = .convertToSnakeCase
    foundation.outputFormatting = .sortedKeys
    let tagged = FSTagged(tagName: "b", counts: ["camelKey": 3], nested: [["deepKey": 4]])
    #expect(try JSON.Encoder(coding: .init(keyStrategy: .snakeCase), outputFormatting: .sortedKeys).encode(tagged) == foundation.encode(tagged))
}

@Test func dateStrategiesOnBothPaths() throws {
    let stamp = FSStamp(at: Date(timeIntervalSince1970: 1_700_000_000.25), blob: Data([0xDE, 0xAD]), ratio: 0.5)
    let hex = JSONCodingOptions.DataStrategy.custom(
        encode: { .string($0.map { String(format: "%02x", $0) }.joined()) },
        decode: { value in
            guard case .string(let text) = value else { throw DecodingError.typeMismatch(Data.self, .init(codingPath: [], debugDescription: "hex")) }
            var bytes: [UInt8] = []
            var index = text.startIndex
            while index < text.endIndex {
                let next = text.index(index, offsetBy: 2)
                bytes.append(UInt8(text[index..<next], radix: 16)!)
                index = next
            }
            return Data(bytes)
        })
    let strategies: [(JSONCodingOptions.DateStrategy, String)] = [
        (.millisecondsSince1970, #""at":1700000000250"#),
        (.secondsSince1970, #""at":1700000000.25"#),
        (.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)), #""at":"2023-11-14T22:13:20.250Z""#),
        (.custom(encode: { .number(JSONNumber(integer: Int($0.timeIntervalSince1970))) },
                 decode: { Date(timeIntervalSince1970: Double(try $0.decode(Int.self))) }), #""at":1700000000"#),
    ]
    for (strategy, spelling) in strategies {
        let coding = JSONCodingOptions(dateStrategy: strategy, dataStrategy: hex)
        let codable = try codableEncode(stamp, coding: coding)
        let direct = try JSON.encode(stamp, coding: coding)
        #expect(codable == direct)
        let text = String(decoding: codable, as: UTF8.self)
        #expect(text.contains(spelling), "\(text)")
        #expect(text.contains(#""blob":"dead""#))
        let viaCodable = try codableDecode(FSStamp.self, from: codable, coding: coding)
        let viaDirect = try JSON.decode(FSStamp.self, from: codable, coding: coding)
        #expect(abs(viaCodable.at.timeIntervalSince1970 - viaDirect.at.timeIntervalSince1970) < 1)
        #expect(viaCodable.blob == stamp.blob && viaDirect.blob == stamp.blob)
    }
}

@Test func nonFiniteFloatsAsStrings() throws {
    let strategy = JSONCodingOptions.NonFiniteFloatStrategy.convertToString(positiveInfinity: "+Inf", negativeInfinity: "-Inf", nan: "NaN")
    let values: [Double] = [1.5, .infinity, -.infinity, .nan]
    var encoder = JSON.Encoder()
    encoder.nonConformingFloatEncodingStrategy = strategy
    let data = try encoder.encode(values)
    let foundation = Foundation.JSONEncoder()
    foundation.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "+Inf", negativeInfinity: "-Inf", nan: "NaN")
    #expect(data == (try foundation.encode(values)))
    var decoder = JSON.Decoder()
    decoder.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "+Inf", negativeInfinity: "-Inf", nan: "NaN")
    let decoded = try decoder.decode([Double].self, from: data)
    #expect(decoded[0] == 1.5 && decoded[1] == .infinity && decoded[2] == -.infinity && decoded[3].isNaN)
    #expect(throws: EncodingError.self) { try JSON.encode(values) }
    #expect(throws: DecodingError.self) { try JSON.decode([Double].self, from: data) }

    let stamp = FSStamp(at: Date(timeIntervalSince1970: 0), blob: Data(), ratio: -.infinity)
    let direct = try encoder.encode(stamp)
    #expect(try codableEncode(stamp, coding: encoder.coding) == direct)
    #expect(String(decoding: direct, as: UTF8.self).contains(#""ratio":"-Inf""#))
    #expect(try decoder.decode(FSStamp.self, from: direct).ratio == -.infinity)
}

@Test func foundationStyleFacadeLayoutAndPaths() throws {
    let profile = FSProfile(imageURL: "a/b", userID: 1, displayName: "Ada")
    var encoder = JSON.Encoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    let text = String(decoding: try encoder.encode(profile), as: UTF8.self)
    #expect(text.hasPrefix("{\n  \"displayName\""))
    #expect(text.contains("a/b"))
    #expect(try JSON.Decoder().decode(FSProfile.self, from: Data(text.utf8)) == profile)
    #expect(try JSON.decode(FSProfile.self, from: JSON.encode(profile)) == profile)
    #expect(try JSON.Decoder().decode(FSProfile.self, from: encoder.encodeValue(profile)) == profile)

    // JSONDecodable models take the direct path, where the unknown-member policy applies.
    var strict = JSON.Decoder()
    strict.unknownMembers = .reject
    let extra = Data(#"{"at":0,"blob":"","ratio":1,"extra":true}"#.utf8)
    #expect(throws: DecodingError.self) { try strict.decode(FSStamp.self, from: extra) }
    #expect(try JSON.Decoder().decode(FSStamp.self, from: extra).ratio == 1)
}
