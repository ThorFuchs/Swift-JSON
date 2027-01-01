// SPDX-License-Identifier: Apache-2.0
import Testing
import Foundation
@testable import JSON

private func decode<T: Decodable>(_ type: T.Type, _ text: String) throws -> T { try JSONParser().decode(type, from: Data(text.utf8)) }
/// "kind @path" of a decoding failure.
private func failure<T: Decodable>(_ type: T.Type, _ text: String) -> String {
    func path(_ context: DecodingError.Context) -> String {
        context.codingPath.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: "/")
    }
    do { _ = try decode(type, text); return "none" }
    catch DecodingError.typeMismatch(_, let context) { return "mismatch @\(path(context))" }
    catch DecodingError.valueNotFound(_, let context) { return "missing value @\(path(context))" }
    catch DecodingError.keyNotFound(let key, let context) { return "missing key \(key.stringValue) @\(path(context))" }
    catch DecodingError.dataCorrupted(let context) { return "corrupted @\(path(context))" }
    catch { return "\(error)" }
}
private struct Lists: Decodable, Equatable { var texts: [String]; var counts: [Int]; var values: [Double] }
private struct Optionals: Decodable, Equatable {
    var text: String?, flag: Bool?, count: Int?, small: Int8?, wide: UInt64?, value: Double?, single: Float?, list: [Int]?, nested: Lists?
}

@Suite struct CodableDecodePathTests {
    @Test func plainArraysDecodeAndReportTheElement() throws {
        let lists = try decode(Lists.self, #"{"texts":["","a\n","é"],"counts":[0,-1,1e2,9223372036854775807],"values":[0,1.5,-2e-3]}"#)
        #expect(lists == Lists(texts: ["", "a\n", "é"], counts: [0, -1, 100, .max], values: [0, 1.5, -0.002]))
        #expect(failure(Lists.self, #"{"texts":["a",1],"counts":[],"values":[]}"#) == "mismatch @texts/1")
        #expect(failure(Lists.self, #"{"texts":[],"counts":[1,"2"],"values":[]}"#) == "mismatch @counts/1")
        #expect(failure(Lists.self, #"{"texts":[],"counts":[1,2,1.5],"values":[]}"#).hasSuffix("@counts/2"))
        #expect(failure(Lists.self, #"{"texts":[],"counts":[],"values":[0,1,true]}"#) == "mismatch @values/2")
        #expect(failure(Lists.self, #"{"texts":{},"counts":[],"values":[]}"#) == "mismatch @texts")
        #expect(failure(Lists.self, #"{"texts":[],"values":[]}"#) == "missing key counts @")
    }
    @Test func optionalMembersDistinguishAbsentNullAndWrongKinds() throws {
        let empty = Optionals()
        #expect(try decode(Optionals.self, "{}") == empty)
        #expect(try decode(Optionals.self, #"{"text":null,"flag":null,"count":null,"small":null,"wide":null,"value":null,"single":null,"list":null,"nested":null}"#) == empty)
        let full = #"{"text":"t","flag":false,"count":-3,"small":-128,"wide":18446744073709551615,"value":0.1,"single":0.5,"list":[1],"nested":{"texts":[],"counts":[],"values":[]}}"#
        #expect(try decode(Optionals.self, full) == Optionals(text: "t", flag: false, count: -3, small: -128, wide: .max, value: 0.1, single: 0.5,
                                                             list: [1], nested: Lists(texts: [], counts: [], values: [])))
        for name in ["text", "flag", "count", "small", "wide", "value", "single", "list", "nested"] {
            #expect(failure(Optionals.self, #"{"\#(name)":[{}]}"#).hasPrefix("mismatch @\(name)"), "\(name)")
        }
        #expect(failure(Optionals.self, #"{"small":128}"#).hasSuffix("@small"))
        #expect(failure(Optionals.self, #"{"nested":{"texts":[],"counts":[null],"values":[]}}"#).hasSuffix("@nested/counts/0"))
    }
    /// The decoder of an array element is reused for the next one, unless the model kept it.
    @Test func aDecoderKeptByAnElementStaysAtItsElement() throws {
        final class Kept: Decodable {
            let decoder: any Decoder
            init(from decoder: any Decoder) throws { self.decoder = decoder }
        }
        let kept = try decode([Kept].self, #"[{"a":1},{"a":2},{"a":3}]"#)
        for (index, element) in kept.enumerated() {
            #expect(element.decoder.codingPath.map(\.intValue) == [index])
            let container = try element.decoder.container(keyedBy: JSONCodingKey.self)
            #expect(try container.decode(Int.self, forKey: JSONCodingKey("a")) == index + 1)
        }
    }
    @Test func retainedContainersKeepTheirPathsAndCursors() throws {
        final class Kept: Decodable {
            let keyed: KeyedDecodingContainer<JSONCodingKey>
            init(from decoder: any Decoder) throws {
                keyed = try decoder.container(keyedBy: JSONCodingKey.self)
            }
        }
        let kept = try decode([Kept].self, #"[{"a":[1,2]},{"a":[3,4]}]"#)
        for (index, item) in kept.enumerated() {
            #expect(item.keyed.codingPath.map(\.intValue) == [index])
            var a = try item.keyed.nestedUnkeyedContainer(forKey: JSONCodingKey("a"))
            var b = a
            #expect(try a.decode(Int.self) == 2 * index + 1)
            #expect(try a.decode(Int.self) == 2 * index + 2)
            #expect(try b.decode(Int.self) == 2 * index + 1)
            #expect(a.isAtEnd && !b.isAtEnd)
        }
    }
    @Test func longExactKeyLookupAndOptionalMiss() throws {
        struct Lookup: Decodable {
            let found: Int?
            let absent: Int?
            init(from decoder: any Decoder) throws {
                let c = try decoder.container(keyedBy: JSONCodingKey.self)
                let prefix = String(repeating: "x", count: 8192)
                found = try c.decodeIfPresent(Int.self, forKey: JSONCodingKey(prefix + "a"))
                absent = try c.decodeIfPresent(Int.self, forKey: JSONCodingKey(prefix + "b"))
            }
        }
        let key = String(repeating: "x", count: 8192) + "a"
        let value = try decode(Lookup.self, "{\"\(key)\":42}")
        #expect(value.found == 42 && value.absent == nil)
    }
    @Test func canonicallyEquivalentKeysAreNotCollapsed() throws {
        #expect(throws: (any Error).self) { try decode([String: Int].self, "{\"é\":1,\"e\u{301}\":2}") }
        #expect(try decode([String: Int].self, "{\"é\":1,\"e\":2}") == ["é": 1, "e": 2])
        #expect(try decode([String: Int].self, #"{"\u0065":1,"f":2}"#) == ["e": 1, "f": 2])
    }
    @Test func limitsAndLedgersShareOneMetricOrder() {
        for (position, metric) in JSONResourceMetric.allCases.enumerated() { #expect(metric.index == position) }
        var limits = JSONLimits.balanced
        limits[.stringBytes] = 12_345
        #expect(limits.orderedMaxima.enumerated().allSatisfy { $1 == limits[JSONResourceMetric.allCases[$0]] })
    }
}
