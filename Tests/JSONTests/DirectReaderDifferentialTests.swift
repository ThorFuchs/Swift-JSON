// SPDX-License-Identifier: Apache-2.0
import Testing
import Foundation
@testable import JSON

// Models decoded on both paths. The JSONDecodable conformances have the shape that
// `@JSONCodable` generates: a field table, one optional per field, a member loop,
// missing-field checks in declaration order.
private struct DRPoint: Codable, Equatable, JSONDecodable {
    var x: Double
    var y: Double?
    var tag: String
    var ids: [Int64]
    var meta: [String: Int]?
    var any: JSON?
    var small: UInt8?

    static let fields = JSONFieldTable(["x", "y", "tag", "ids", "meta", "any", "small"])
    static func decode(from reader: inout JSONReader) throws -> DRPoint {
        var x: Double?, y: Double?, tag: String?, ids: [Int64]?, meta: [String: Int]?, any: JSON?, small: UInt8?
        var object = try reader.beginObject()
        while let field = try reader.nextField(in: fields, &object) {
            switch field {
            case 0: x = try reader.decode(Double.self)
            case 1: y = try Optional<Double>.decode(from: &reader)
            case 2: tag = try reader.decode(String.self)
            case 3: ids = try [Int64].decode(from: &reader)
            case 4: meta = try Optional<[String: Int]>.decode(from: &reader)
            case 5: any = try Optional<JSON>.decode(from: &reader)
            case 6: small = try Optional<UInt8>.decode(from: &reader)
            default: try reader.skipValue()
            }
        }
        guard let x else { throw reader.missingField(0, in: fields) }
        guard let tag else { throw reader.missingField(2, in: fields) }
        guard let ids else { throw reader.missingField(3, in: fields) }
        return DRPoint(x: x, y: y, tag: tag, ids: ids, meta: meta, any: any, small: small)
    }
}
private struct DRDocument: Codable, Equatable, JSONDecodable {
    var name: String
    var points: [DRPoint]
    var flag: Bool
    var number: JSONNumber?

    static let fields = JSONFieldTable(["name", "points", "flag", "number"])
    static func decode(from reader: inout JSONReader) throws -> DRDocument {
        var name: String?, points: [DRPoint]?, flag: Bool?, number: JSONNumber?
        var object = try reader.beginObject()
        while let field = try reader.nextField(in: fields, &object) {
            switch field {
            case 0: name = try reader.decode(String.self)
            case 1: points = try [DRPoint].decode(from: &reader)
            case 2: flag = try reader.decode(Bool.self)
            case 3: number = try Optional<JSONNumber>.decode(from: &reader)
            default: try reader.skipValue()
            }
        }
        guard let name else { throw reader.missingField(0, in: fields) }
        guard let points else { throw reader.missingField(1, in: fields) }
        guard let flag else { throw reader.missingField(2, in: fields) }
        return DRDocument(name: name, points: points, flag: flag, number: number)
    }
}

private func describe(_ error: any Error) -> String {
    switch error {
    case let failure as JSONFailure: return "failure \(failure)"
    case let error as DecodingError:
        func path(_ keys: [any CodingKey]) -> String { keys.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: "/") }
        switch error {
        case .typeMismatch(_, let context): return "typeMismatch @\(path(context.codingPath))"
        case .valueNotFound(_, let context): return "valueNotFound @\(path(context.codingPath))"
        case .keyNotFound(let key, let context): return "keyNotFound \(key.stringValue) @\(path(context.codingPath))"
        case .dataCorrupted(let context): return "dataCorrupted @\(path(context.codingPath)) \(context.debugDescription)"
        @unknown default: return "\(error)"
        }
    default: return "other \(error)"
    }
}
/// A decoded value or the description of the failure.
private enum Outcome<T: Equatable>: Equatable, CustomStringConvertible {
    case ok(T), failed(String)
    var accepted: Bool { if case .ok = self { true } else { false } }
    var description: String { switch self { case .ok(let value): "ok \(value)"; case .failed(let text): text } }
    func hasPrefix(_ prefix: String) -> Bool { description.hasPrefix(prefix) }
    static func == (lhs: Outcome, rhs: String) -> Bool { lhs.description == rhs }
}
/// The Codable path, chosen by a Decodable-only generic context.
private func codable<T: Decodable & Equatable>(_ type: T.Type, _ bytes: [UInt8], _ parser: JSONParser) -> Outcome<T> {
    do { return .ok(try parser.decode(type, from: Data(bytes))) } catch { return .failed(describe(error)) }
}
private func direct<T: JSONDecodable & Decodable & Equatable>(_ type: T.Type, _ bytes: [UInt8], _ parser: JSONParser,
                                                               coding: JSONCodingOptions = .init()) -> Outcome<T> {
    do { return .ok(try parser.decode(type, from: Data(bytes), coding: coding)) } catch { return .failed(describe(error)) }
}

private let seedDocument = """
{"name":"route","flag":true,"number":1.50,"extra":{"a":[1,{"b":null}],"c":"\\u00e9"},
 "points":[{"x":1.5,"tag":"a","ids":[1,-2,3],"meta":{"k":1,"l":2},"any":{"z":[true,false,null,"s",2e3]}},
           {"y":null,"x":-0.0,"tag":"b\\n","ids":[],"small":255,"unknown":[[[]]]},
           {"tag":"\\ud83d\\ude00","ids":[9223372036854775807],"x":1e-7,"y":12345678901234567890}]}
"""

@Test func directReaderMatchesCodableOnValidAndRejectedInputs() throws {
    let parser = JSONParser()
    let cases: [String] = [
        seedDocument,
        // Grammar and lexical failures (the parser's failure wins on both paths).
        #"{"name":"a","points":[],"flag":true"#, #"{"name":"a","points":[],"flag":true}x"#,
        #"{"name":"a","points":[],"flag":true} 1"#, #"{"name":"a","points":[,],"flag":true}"#,
        #"{"name":"a","points":[],"flag":true,}"#, #"{"name":"a" "points":[],"flag":true}"#,
        #"{"name":"a","points":[],"flag":tru}"#, #"{"name":"\u12","points":[],"flag":true}"#,
        "{\"name\":\"\u{01}\",\"points\":[],\"flag\":true}", #"{"name":"a","points":[01],"flag":true}"#,
        // Duplicates: known, unknown, inside skipped and dictionary objects, escaped spellings.
        #"{"name":"a","name":"b","points":[],"flag":true}"#,
        #"{"name":"a","points":[],"flag":true,"u":1,"u":2}"#,
        #"{"name":"a","points":[],"flag":true,"u":{"v":1,"v":2}}"#,
        #"{"name":"a","points":[{"x":1,"tag":"t","ids":[],"meta":{"k":1,"k":2}}],"flag":true}"#,
        #"{"name":"a","n\u0061me":"b","points":[],"flag":true}"#,
        #"{"name":"a","points":[],"flag":true,"\u0075":1,"u":2}"#,
        // Model failures: kinds, nulls, missing members, ranges, conversions, nesting.
        #"{"name":1,"points":[],"flag":true}"#, #"{"name":null,"points":[],"flag":true}"#,
        #"{"points":[],"flag":true}"#, #"{"name":"a","points":[]}"#, #"[]"#, #""s""#,
        #"{"name":"a","points":[{"x":1,"tag":"t","ids":[1.5]}],"flag":true}"#,
        #"{"name":"a","points":[{"x":1,"tag":"t","ids":[1],"small":256}],"flag":true}"#,
        #"{"name":"a","points":[{"x":1e400,"tag":"t","ids":[]}],"flag":true}"#,
        #"{"name":"a","points":[{"x":1,"ids":[]}],"flag":true}"#,
        #"{"name":"a","points":[{"x":1,"tag":"t","ids":[]},{"x":"1","tag":"t","ids":[]}],"flag":true}"#,
        #"{"name":"a","points":[{"x":1,"tag":"t","ids":{}}],"flag":true}"#,
        #"{"name":"a","points":[{"x":1,"tag":"t","ids":[],"meta":{"k":"v"}}],"flag":true}"#,
        #"{"name":"a","points":[{"x":1,"tag":"t","ids":[],"meta":{"e\u0301":1,"\u00e9":2}}],"flag":true}"#,
        #"{"name":"a","points":[null],"flag":true}"#, #"{"name":"a","points":null,"flag":true}"#,
        // Invalid input after a model failure: the syntax failure wins, as on the Codable path.
        #"{"name":1,"points":[],"flag":true,"x":tru}"#, #"{"points":[],"flag":true,"dup":1,"dup":2}"#,
    ]
    for text in cases {
        let bytes = Array(text.utf8)
        #expect(direct(DRDocument.self, bytes, parser) == codable(DRDocument.self, bytes, parser), "\(text)")
    }
    // Scalars and containers at the root.
    for text in ["1", "-0", "1.0", "1e2", "300", "\"x\"", "null", "[1,2]", "{\"a\":1}", " [ ] ", "[1,]", "1 2"] {
        let bytes = Array(text.utf8)
        #expect(direct(Int.self, bytes, parser) == codable(Int.self, bytes, parser), "Int \(text)")
        #expect(direct(UInt8.self, bytes, parser) == codable(UInt8.self, bytes, parser), "UInt8 \(text)")
        #expect(direct(Double.self, bytes, parser) == codable(Double.self, bytes, parser), "Double \(text)")
        #expect(direct(String?.self, bytes, parser) == codable(String?.self, bytes, parser), "String? \(text)")
        #expect(direct([Int].self, bytes, parser) == codable([Int].self, bytes, parser), "[Int] \(text)")
        #expect(direct([String: Int].self, bytes, parser) == codable([String: Int].self, bytes, parser), "dict \(text)")
        #expect(direct(JSON.self, bytes, parser) == codable(JSON.self, bytes, parser), "JSON \(text)")
    }
}

@Test func directReaderHonorsSyntaxAndUnknownMemberPolicy() throws {
    let jsonc = JSONParser(options: .init(syntax: .jsonc))
    let commented = Array("""
    // route
    {"name":"a", /* list */ "points":[{"x":1,"tag":"t","ids":[1,2,],},], "flag":false, "u":{"v":[1,],},}
    """.utf8)
    #expect(direct(DRDocument.self, commented, jsonc) == codable(DRDocument.self, commented, jsonc))
    #expect(direct(DRDocument.self, commented, jsonc).hasPrefix("ok"))
    #expect(direct(DRDocument.self, commented, JSONParser()) == codable(DRDocument.self, commented, JSONParser()))

    var reject = JSONCodingOptions(); reject.unknownMembers = .reject
    let known = Array(#"{"name":"a","points":[{"x":1,"tag":"t","ids":[]}],"flag":true}"#.utf8)
    #expect(direct(DRDocument.self, known, JSONParser(), coding: reject).hasPrefix("ok"))
    let unknown = Array(#"{"name":"a","points":[{"x":1,"tag":"t","ids":[],"w":0}],"flag":true}"#.utf8)
    #expect(direct(DRDocument.self, unknown, JSONParser(), coding: reject) == "dataCorrupted @points/0/w Unknown JSON member")
    // A syntax failure later in the input still wins over the rejected member.
    let invalid = Array(#"{"name":"a","points":[{"x":1,"tag":"t","ids":[],"w":0}],"flag":true"#.utf8)
    #expect(direct(DRDocument.self, invalid, JSONParser(), coding: reject) == codable(DRDocument.self, invalid, JSONParser()))
}

/// Parsing alone, with the input admission of `JSONParser.decode`.
private func parseTape(_ bytes: [UInt8], _ limits: JSONLimits) throws {
    var meter = try JSONWorkMeter(limits: limits, domain: .coding)
    let count = UInt64(bytes.count)
    try meter.require(.inputBytes, count); try meter.work(count); try meter.retain(count)
    _ = try JSONBufferParser(bytes, sink: JSONTapeSink()).parse(meter: &meter)
}

@Test func directReaderFailsAtTheSameResourceCeilings() throws {
    let bytes = Array(seedDocument.utf8)
    let metrics: [JSONResourceMetric] = [.maxDepth, .nodes, .objectMembers, .arrayItems, .retainedBytes,
                                         .stringBytes, .keyBytes, .aggregateTextBytes, .numberTokenBytes, .inputBytes]
    for metric in metrics {
        // Sweep from zero up to the first ceiling both paths accept.
        var ceiling: UInt64 = 0
        var accepted = false
        while !accepted && ceiling <= 4096 {
            defer { ceiling += metric == .retainedBytes ? 8 : 1 }
            var limits = JSONLimits.balanced; limits[metric] = ceiling
            let parser = JSONParser(options: .init(limits: limits))
            let expected = codable(DRDocument.self, bytes, parser), actual = direct(DRDocument.self, bytes, parser)
            accepted = expected.accepted
            // Codable decoding retains its own state on top of the parsed tape; the
            // direct path keeps no tape, so near this ceiling it may accept where the
            // Codable path fails, but never beyond what parsing alone admits.
            if metric == .retainedBytes, actual.accepted, !expected.accepted, (try? parseTape(bytes, limits)) != nil,
               expected.hasPrefix("failure"), expected.description.contains("retainedBytes") { continue }
            #expect(actual == expected, "\(metric) = \(ceiling)")
        }
        #expect(accepted, "\(metric) never accepted")
    }
}

@Test func directReaderMatchesCodableOnMutatedInputs() throws {
    let seed = Array(seedDocument.utf8)
    let alphabet = Array(#"{}[]:,"\ 0123456789-+.eEtfnulxyz"#.utf8) + [0x00, 0x1f, 0x80, 0xc3, 0xe2, 0xff]
    var state: UInt64 = 0x9e3779b97f4a7c15
    func next(_ bound: Int) -> Int {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Int((state >> 33) % UInt64(bound))
    }
    let parser = JSONParser()
    var accepted = 0
    for _ in 0..<1500 {
        var bytes = seed
        for _ in 0...next(2) {
            let position = next(bytes.count)
            switch next(3) {
            case 0: bytes[position] = alphabet[next(alphabet.count)]
            case 1: bytes.remove(at: position)
            default: bytes.insert(alphabet[next(alphabet.count)], at: position)
            }
        }
        let expected = codable(DRDocument.self, bytes, parser)
        if expected.hasPrefix("ok") { accepted += 1 }
        let actual = direct(DRDocument.self, bytes, parser)
        // Model failures are found in document order on the direct path and in
        // declaration order on the Codable path; both must still be model failures.
        if expected.hasPrefix("failure") || expected.hasPrefix("ok") || actual.hasPrefix("failure") || actual.hasPrefix("ok") {
            #expect(actual == expected, "\(String(decoding: bytes, as: UTF8.self))")
        }
    }
    #expect(accepted > 0)
}

@Test func directReaderDecodesJSONLikeTheValueParser() throws {
    let texts = [seedDocument, "[]", "{}", "[{\"a\":[{}]}]", "\"\\u0000\"", "-1.25e-3", "[1,{\"a\":1,\"a\":2}]", "[1", "{\"a\" 1}"]
    for text in texts {
        let bytes = Array(text.utf8)
        let expected: Outcome<JSON>
        do { expected = .ok(try JSONParser().parse(Data(bytes))) } catch { expected = .failed(describe(error)) }
        #expect(direct(JSON.self, bytes, JSONParser()) == expected, "\(text)")
    }
}

/// A type with only a Codable conformance, read through the Codable bridge.
private struct DRLegacy: Codable, Equatable {
    var code: Int
    var label: String?
}
private struct DRFoundationTypes: Codable, Equatable, JSONDecodable {
    var when: Date
    var blob: Data
    var link: URL
    var amount: Decimal
    var legacy: DRLegacy?
    var history: [Date]

    static let fields = JSONFieldTable(["when", "blob", "link", "amount", "legacy", "history"])
    static func decode(from reader: inout JSONReader) throws -> DRFoundationTypes {
        var when: Date?, blob: Data?, link: URL?, amount: Decimal?, legacy: DRLegacy?, history: [Date]?
        var object = try reader.beginObject()
        while let field = try reader.nextField(in: fields, &object) {
            switch field {
            case 0: when = try reader.decode(Date.self)
            case 1: blob = try reader.decode(Data.self)
            case 2: link = try reader.decode(URL.self)
            case 3: amount = try reader.decode(Decimal.self)
            case 4: legacy = try reader.decode(DRLegacy?.self)
            case 5: history = try reader.decode([Date].self)
            default: try reader.skipValue()
            }
        }
        guard let when else { throw reader.missingField(0, in: fields) }
        guard let blob else { throw reader.missingField(1, in: fields) }
        guard let link else { throw reader.missingField(2, in: fields) }
        guard let amount else { throw reader.missingField(3, in: fields) }
        guard let history else { throw reader.missingField(5, in: fields) }
        return DRFoundationTypes(when: when, blob: blob, link: link, amount: amount, legacy: legacy, history: history)
    }
}
private func codable<T: Decodable & Equatable>(_ type: T.Type, _ bytes: [UInt8], coding: JSONCodingOptions) -> Outcome<T> {
    do { return .ok(try JSONParser().decode(type, from: Data(bytes), coding: coding)) } catch { return .failed(describe(error)) }
}

@Test func directReaderMatchesCodableForFoundationTypesAndStrategies() throws {
    let texts: [(String, String, String)] = [
        // (when, blob, history) per strategy family; the rest is shared.
        ("1000.5", #""AQID""#, "[0,-1.5]"),
        ("0", "[0,255]", "[1]"),
        (#""2026-12-17T10:20:30.250+01:00""#, "[1,2,3]", #"["1970-01-01T00:00:00.000Z"]"#),
        (#""not a date""#, #""@@""#, "[true]"),
        ("\"\(String(repeating: "9", count: 130))\"", "[256]", "{}"),
    ]
    let rest = [
        #""link":"https://example.com/a?b=c","amount":12.3400,"legacy":{"code":7,"label":"x"}"#,
        #""link":"https://example.com","amount":-1e3,"legacy":null"#,
        #""link":"","amount":1,"legacy":{"code":"7"}"#,
        #""link":"https://example.com","amount":"1","legacy":{"label":"x"}"#,
        #""link":"https://example.com","amount":1e999999,"legacy":{"code":1,"code":2}"#,
    ]
    let strategies: [(JSONCodingOptions.DateStrategy, JSONCodingOptions.DataStrategy)] = [
        (.deferredToDate, .base64), (.secondsSince1970, .deferredToData), (.iso8601, .base64), (.iso8601, .deferredToData),
    ]
    var accepted = 0
    for (date, data) in strategies {
        let coding = JSONCodingOptions(dateStrategy: date, dataStrategy: data)
        for (when, blob, history) in texts {
            for tail in rest {
                let bytes = Array(#"{"when":\#(when),"blob":\#(blob),"history":\#(history),\#(tail)}"#.utf8)
                let expected = codable(DRFoundationTypes.self, bytes, coding: coding)
                if expected.accepted { accepted += 1 }
                #expect(direct(DRFoundationTypes.self, bytes, JSONParser(), coding: coding) == expected,
                        "\(date) \(data) \(String(decoding: bytes, as: UTF8.self))")
            }
        }
    }
    #expect(accepted >= 6)
}

// Keys are matched by their quoted bytes first; everything the shortcut must refuse
// goes through the lexer.
private struct DRKeys: Codable, Equatable, JSONDecodable, JSONEncodable {
    var empty: Int, quoted: Int, wide: String, inner: [String: [String: Int]]
    enum CodingKeys: String, CodingKey { case empty = "", quoted = "a\"b", wide = "größe", inner }
    static let fields = JSONFieldTable(["", "a\"b", "größe", "inner"])
    static func decode(from reader: inout JSONReader) throws -> DRKeys {
        var empty: Int?, quoted: Int?, wide: String?, inner: [String: [String: Int]]?
        var object = try reader.beginObject()
        while let field = try reader.nextField(in: fields, &object) {
            switch field {
            case 0: empty = try reader.decode(Int.self)
            case 1: quoted = try reader.decode(Int.self)
            case 2: wide = try reader.decode(String.self)
            case 3: inner = try [String: [String: Int]].decode(from: &reader)
            default: try reader.skipValue()
            }
        }
        guard let empty else { throw reader.missingField(0, in: fields) }
        guard let quoted else { throw reader.missingField(1, in: fields) }
        guard let wide else { throw reader.missingField(2, in: fields) }
        guard let inner else { throw reader.missingField(3, in: fields) }
        return DRKeys(empty: empty, quoted: quoted, wide: wide, inner: inner)
    }
    func encode(to emitter: inout JSONEmitter) throws {
        try emitter.beginObject()
        try emitter.writeKey(0, in: Self.fields); try emitter.encode(empty)
        try emitter.writeKey(1, in: Self.fields); try emitter.encode(quoted)
        try emitter.writeKey(2, in: Self.fields); try emitter.encode(wide)
        try emitter.writeKey(3, in: Self.fields); try inner.encode(to: &emitter)
        try emitter.endObject()
    }
}

@Test func directReaderMatchesKeysAndNestedTables() throws {
    // Dictionaries past 16 keys inside one another: each open object keeps its own key table.
    let many = (0..<40).map { "\"k\($0)\":\($0)" }.joined(separator: ",")
    let nested = "{" + (0..<20).map { "\"o\($0)\":{\(many)}" }.joined(separator: ",") + "}"
    let head = "\"\":1,\"a\\\"b\":2,\"größe\":\"ü\\n🦊\""
    var inputs = [
        "{\(head),\"inner\":\(nested)}", "{\(head),\"inner\":{}}",
        "{\(head),\"inner\":{\"x\":{\(many),\"k3\":1}}}",
        "{\(head),\"inner\":" + nested.dropLast() + ",\"o7\":{}}}",
        "{\(head),\"inner\":" + nested.dropLast() + ",\"o20\":{\"k\":true}}}",
        "{\"\":1,\"a\"b\":2}", "{\"\":1,\"\":2}", "{\"\":1,\"a\\u0022b\":2,\"gr\\u00f6ße\":\"x\",\"inner\":{}}",
        "{\"\" 1}", "{\"\":1,\"a\\\"b\":true}", "{\"\":1,\"a\\\"b\":2,\"größe\":3}", "{\"\":1,\"a\\\"b", "{\"\"",
    ].map { Array($0.utf8) }
    // Invalid UTF-8 and unescaped control characters inside a value read as text.
    for bad: [UInt8] in [[0xFF], [0xE2, 0x82], [0xF0, 0x9F, 0xA6], [0xED, 0xA0, 0x80], [0x01], [0xC3]] {
        inputs.append(Array("{\"\":1,\"a\\\"b\":2,\"größe\":\"long enough text ä".utf8) + bad + Array("\",\"inner\":{}}".utf8))
    }
    let parser = JSONParser(options: .init(limits: .offline))
    for bytes in inputs {
        #expect(direct(DRKeys.self, bytes, parser) == codable(DRKeys.self, bytes, parser), "\(String(decoding: bytes, as: UTF8.self).prefix(200))")
    }
    // Sorted keys: nested objects keep separate member orders.
    let model = try parser.decode(DRKeys.self, from: inputs[0], coding: .init(limits: .offline)) as DRKeys
    for indentation in [nil, 2] {
        let writer = JSONWriter(options: .init(limits: .offline, indentation: indentation, keyOrder: .scalar))
        func viaCodable<T: Encodable>(_ value: T) throws -> Data { try writer.encode(value, coding: .init(limits: .offline)) }
        let emitted: Data = try writer.encode(model, coding: .init(limits: .offline))
        #expect(try emitted == viaCodable(model))
    }
}
