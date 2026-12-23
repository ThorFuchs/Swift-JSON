// SPDX-License-Identifier: Apache-2.0
import Testing
import Foundation
@testable import JSON

/// The failure of an operation, or nil when it succeeds.
private func failure(_ body: () throws -> Void) -> JSONFailure? {
    do { try body(); return nil } catch { return error as? JSONFailure }
}
private func same(_ verdict: JSONFailure?, _ path: String, _ body: () throws -> Void) {
    let other = failure(body)
    #expect(other == verdict, "\(path)")
}
/// Reads `text` on every complete-input path and requires the same verdict from each.
private func reading(_ text: String, _ profile: JSONInteroperability = .iJSON) -> JSONFailure? {
    let parser = JSONParser(options: .init(interoperability: profile)), bytes = Array(text.utf8)
    let verdict = failure { _ = try parser.parse(bytes) }
    same(verdict, "token machine: \(text)") {
        var meter = try JSONWorkMeter(limits: .balanced, domain: .parsing)
        _ = try parser.parseWithTokenMachine(bytes, meter: &meter)
    }
    same(verdict, "document: \(text)") { _ = try parser.parseDocument(Data(bytes)) }
    same(verdict, "Codable: \(text)") { _ = try parser.decode(Tree.self, from: bytes) }
    same(verdict, "direct: \(text)") { _ = try parser.decode(DirectTree.self, from: bytes) }
    return verdict
}
/// Writes `value` on every writing path and requires the same verdict from each.
private func writing(_ value: JSON, _ profile: JSONInteroperability = .iJSON) -> JSONFailure? {
    let writer = JSONWriter(options: .init(interoperability: profile))
    let verdict = failure { _ = try writer.write(value) }
    same(verdict, "cursor: \(value)") {
        var meter = try JSONWorkMeter(limits: .balanced, domain: .writing)
        _ = try writer.writeWithCursor(value, meter: &meter)
    }
    same(verdict, "Codable: \(value)") { _ = try writer.encode(Tree(value: value)) }
    same(verdict, "direct: \(value)") { _ = try writer.encode(DirectTree(value: value)) }
    return verdict
}
/// Any document through `Codable`.
private struct Tree: Codable {
    let value: JSON
    init(value: JSON) { self.value = value }
    init(from decoder: any Decoder) throws { value = try JSON(from: decoder) }
    func encode(to encoder: any Encoder) throws { try value.encode(to: encoder) }
}
/// Any document through `JSONReader` and `JSONEmitter`.
private struct DirectTree: JSONDecodable, JSONEncodable {
    let value: JSON
    static func decode(from reader: inout JSONReader) throws -> DirectTree { .init(value: try reader.decodeJSON()) }
    func encode(to emitter: inout JSONEmitter) throws { try emitter.encode(value) }
}

@Test func iJSONAcceptsNumbersThatSurviveBinary64() throws {
    let accepted = [
        "0", "-0", "0.0", "0e999", "1", "-1.50", "0.1", "1E3", "9007199254740991", "9007199254740992",
        "1e23", "100000000000000000000", "3.141592653589793", "0.30000000000000004",
        "1.7976931348623157e308", "-1.7976931348623157e+308", "2.2250738585072014e-308", "5e-324",
        "123456789012345000000000000000", "0.000000000000000000000000000001",
    ]
    for text in accepted {
        #expect(reading("[\(text)]") == nil, "\(text)")
        let value = try JSONParser().parse("[\(text)]")
        #expect(writing(value) == nil, "\(text)")
        // An accepted number always has RFC 8785 bytes without rounding.
        #expect(throws: Never.self) { _ = try JSONCanonicalWriter().write(value) }
    }
}

@Test func iJSONRefusesNumbersBeyondBinary64AtTheirToken() throws {
    // The first two are the examples of RFC 7493 section 2.2.
    let precision = ["3.141592653589793238462643383279", "9007199254740993", "-9007199254740993", "1152921504606846976",
                     "0.10000000000000001", "18446744073709551615", "4e-324", "123456789.123456789123"]
    let range = ["1E400", "-1e400", "1.8e308", "1e-400", "-1e-400", "2e-324", "1e4000"]
    let inRange = JSONInteroperability(numbers: .binary64Range)
    for text in precision + range {
        let refused = JSONFailure(.interoperability, code: .numberBeyondBinary64, location: .init(byteOffset: 5))
        #expect(reading("{\"a\":\(text)}") == refused, "\(text)")
        let value = try JSONParser().parse("[\(text)]")
        #expect(writing(value) == JSONFailure(.interoperability, code: .numberBeyondBinary64), "\(text)")
        #expect((reading("{\"a\":\(text)}", inRange) == nil) == precision.contains(text), "\(text)")
        #expect((writing(value, inRange) == nil) == precision.contains(text), "\(text)")
        #expect(reading("[\(text)]", .unrestricted) == nil && writing(value, .unrestricted) == nil, "\(text)")
    }
}

@Test func iJSONNumberRuleMatchesTheCanonicalWriterOnRandomDecimals() throws {
    var generator = SystemRandomNumberGenerator()
    let parser = JSONParser(options: .init(interoperability: .iJSON))
    for _ in 0..<20_000 {
        let digits = (0..<Int.random(in: 1...20, using: &generator)).map { _ in String(Int.random(in: 0...9, using: &generator)) }.joined()
        let text = "1\(digits)e\(Int.random(in: -345...310, using: &generator))"
        let value = try JSONParser().parse(text)
        let canonical = failure { _ = try JSONCanonicalWriter().write(value) }
        let profile = failure { _ = try parser.parse(text) }
        #expect((profile == nil) == (canonical == nil), "\(text)")
    }
    // Every finite Double is written with digits that pass.
    for _ in 0..<4_000 {
        let value = Double(bitPattern: UInt64.random(in: 0...UInt64.max, using: &generator))
        guard value.isFinite else { continue }
        same(nil, "\(value)") { _ = try parser.parse(JSONWriter().encode([value])) }
    }
}

@Test func iJSONRefusesNoncharactersInTextAndMemberNames() throws {
    var noncharacters = Array(UInt32(0xFDD0)...0xFDEF)
    for plane in UInt32(0)...16 { noncharacters += [plane << 16 | 0xFFFE, plane << 16 | 0xFFFF] }
    #expect(noncharacters.count == 66)
    let refused = JSONFailure(.interoperability, code: .noncharacter, location: .init(byteOffset: 1))
    for code in noncharacters {
        let scalar = try #require(Unicode.Scalar(code)), text = "é\(scalar)x"
        #expect(reading("[\"\(text)\"]") == refused, "U+\(String(code, radix: 16))")
        #expect(reading("{\"\(text)\":0}") == refused, "U+\(String(code, radix: 16))")
        let escaped = String(scalar).utf16.map { unit in
            let hex = String(unit, radix: 16); return "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
        }.joined()
        #expect(reading("[\"\(escaped)\"]") == refused, "\(escaped)")
        #expect(writing([.string(text)])?.code == .noncharacter)
        #expect(writing(try JSONParser().parse("{\"\(text)\":0}"))?.code == .noncharacter)
        #expect(reading("[\"\(text)\"]", .unrestricted) == nil)
    }
    // Every other scalar passes, whatever surrounds it.
    let excluded = Set(noncharacters)
    let parser = JSONParser(options: .init(limits: .offline, interoperability: .iJSON))
    var text = ""
    for code in UInt32(0xA0)...0x10FFFF where !excluded.contains(code) {
        if let scalar = Unicode.Scalar(code) { text.unicodeScalars.append(scalar) }
        if text.utf8.count > 60_000 || code == 0x10FFFD { #expect(throws: Never.self) { _ = try parser.parse("[\"\(text)\"]") }; text = "" }
    }
}

@Test func strictParsingAlreadyMeetsTheOtherMessageConstraints() {
    // Unpaired surrogates (section 2.1), duplicate names after unescaping (2.3) and
    // invalid UTF-8 are syntax failures with and without the profile.
    for text in [#"["\ud800"]"#, #"["\udc00"]"#, #"["\ud800\u0041"]"#, #"{"\udfff":1}"#, #"{"a":1,"\u0061":2}"#] {
        for profile in [JSONInteroperability.unrestricted, .iJSON] {
            #expect(reading(text, profile)?.category == .syntax, "\(text)")
        }
    }
    #expect(throws: JSONFailure.self) { _ = try JSONParser().parse([91, 34, 0xED, 0xA0, 0x80, 34, 93]) }
}

@Test func containerRootIsASeparateRequirement() throws {
    let container = JSONInteroperability(requiresContainerRoot: true)
    for text in ["1", " \"a\"", "true", "null"] {
        let start = UInt64(text.prefix { $0 == " " }.count)
        #expect(reading(text) == nil, "\(text)")
        #expect(reading(text, container) == JSONFailure(.interoperability, code: .scalarRoot, location: .init(byteOffset: start)), "\(text)")
        #expect(writing(try JSONParser().parse(text), container) == JSONFailure(.interoperability, code: .scalarRoot), "\(text)")
    }
    for text in ["[]", "{}", "[1]", "{\"a\":null}"] {
        #expect(reading(text, container) == nil, "\(text)")
        #expect(writing(try JSONParser().parse(text), container) == nil, "\(text)")
    }
}

@Test func interoperabilityNeverHidesSyntaxFailuresOrChangesOutput() throws {
    // The first violation in the input wins, whichever kind it is.
    #expect(reading("[1e400,}")?.code == .numberBeyondBinary64)
    #expect(reading("[1,},1e400]")?.code == .invalidSyntax)
    let text = #"{"b":2.50,"a":[1E3,"é"]}"#
    let value = try JSONParser(options: .init(interoperability: .iJSON)).parse(text)
    let plain = JSONWritingOptions(indentation: 2, keyOrder: .scalar, numberStyle: .preserved)
    let profiled = JSONWritingOptions(indentation: 2, keyOrder: .scalar, numberStyle: .preserved, interoperability: .iJSON)
    #expect(try JSONWriter(options: plain).write(value) == JSONWriter(options: profiled).write(value))
    #expect(JSONParsingOptions().interoperability == .unrestricted && JSONWritingOptions().interoperability == .unrestricted)
    #expect(JSONInteroperability() == .unrestricted)
    // Comments stay whitespace, so a JSONC file can be held to the profile.
    let commented = JSONParser(options: .init(syntax: .jsonc, interoperability: .iJSON))
    #expect(throws: Never.self) { _ = try commented.parse("[1] // 1e400 \u{FFFE}") }
}

@Test func foundationStyleCodersApplyTheProfile() throws {
    struct Record: Codable, Equatable { var id: UInt64 }
    var encoder = JSON.Encoder(), decoder = JSON.Decoder()
    encoder.interoperability = .iJSON; decoder.interoperability = .iJSON
    let safe = Record(id: 9_007_199_254_740_991), unsafe = Record(id: 9_007_199_254_740_993)
    #expect(try decoder.decode(Record.self, from: encoder.encode(safe)) == safe)
    let written = failure { _ = try encoder.encode(unsafe) }
    #expect(written?.code == .numberBeyondBinary64)
    let bytes = try JSON.Encoder().encode(unsafe)
    let read = failure { _ = try decoder.decode(Record.self, from: bytes) }
    #expect(read?.code == .numberBeyondBinary64)
    #expect(try JSON.Decoder().decode(Record.self, from: bytes) == unsafe)
}

@Test func iJSONCostsFewUnitsPerNumber() throws {
    // 17-digit doubles are common in real data: the profile must not use up the numeric
    // work quota that the same document needs without it.
    let bytes = try JSONWriter().encode((1...5_000).map { Double($0).squareRoot() / 3 })
    var plain = JSONOperationStatistics(), profiled = JSONOperationStatistics()
    _ = try JSONParser().parseData(bytes, statistics: &plain)
    _ = try JSONParser(options: .init(interoperability: .iJSON)).parseData(bytes, statistics: &profiled)
    #expect(profiled[.numericWorkUnits] <= plain[.numericWorkUnits] + 2 * 5_000)
}

@Test func iJSONChecksFieldNamesOfDirectModels() throws {
    struct Named: JSONEncodable {
        static let fields = JSONFieldTable(["a\u{FFFE}"])
        func encode(to emitter: inout JSONEmitter) throws {
            try emitter.beginObject(); try emitter.writeKey(0, in: Self.fields); try emitter.encode(1); try emitter.endObject()
        }
    }
    let refused = failure { _ = try JSONWriter(options: .init(interoperability: .iJSON)).encode(Named()) }
    #expect(refused?.code == .noncharacter)
    #expect(throws: Never.self) { _ = try JSONWriter().encode(Named()) }
}
