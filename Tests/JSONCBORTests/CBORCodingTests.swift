// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import JSON
import JSONCBOR

private struct Everything: Codable, Equatable {
    var text = "a", flag = true, small: Int8 = -128, large = UInt64.max, wide: Int128 = -1 << 100, wideList: [UInt128] = [.max], half: Float = 0.1, double = 0.1
    var data = Data([1, 2]), url = URL(string: "https://example.com/a?b")!, price = Decimal(string: "273.15")!, exact: JSONNumber = 7
    var missing: Int?, items = [1, 2], nested = [["a": 1]], byNumber = [1: "x", -2: "y"], json: JSON = ["a": [jsonHalf, nil]], raw: CBOR = .tagged(99, .bytes([1]))
    var identifier = UUID(uuidString: "6BA7B810-9DAD-11D1-80B4-00C04FD430C8")!, choice = Choice.second("b")
    enum Choice: Codable, Equatable { case first, second(String) }
}
private struct PublicKey: Codable, Equatable {
    var type: Int, algorithm: Int, curve: Int, x: Data, y: Data
    enum CodingKeys: Int, CodingKey { case type = 1, algorithm = 3, curve = -1, x = -2, y = -3 }
}
private class Animal: Codable { var name = "Rex" }
private final class Dog: Animal {
    var good = true
    enum Key: CodingKey { case good }
    override init() { super.init() }
    required init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        good = try container.decode(Bool.self, forKey: .good)
        try super.init(from: container.superDecoder())
    }
    override func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: Key.self)
        try container.encode(good, forKey: .good); try super.encode(to: container.superEncoder())
    }
}

@Suite struct CBORCodingTests {
    private func item<T: Encodable>(_ value: T, _ encoder: CBOR.Encoder = .init()) throws -> CBOR {
        let item = try encoder.encodeValue(value)
        #expect(try CBOR.parse(encoder.encode(value)) == item)
        return item
    }

    @Test func everyKindOfMember() throws {
        let value = Everything()
        let encoded = try item(value)
        #expect(encoded["data"] == .bytes([1, 2])); #expect(encoded["half"] == .float(Double(Float(0.1)))); #expect(encoded["missing"] == nil)
        #expect(try encoded["wide"]?.number == number(String(value.wide))); #expect(encoded["byNumber"]?[-2] == "y")
        #expect(encoded["raw"] == value.raw); #expect(encoded["json"] == ["a": [0.5, nil]]); #expect(encoded["choice"] == ["second": ["_0": "b"]])
        for deterministic in [false, true] {
            let bytes = try CBOR.Encoder(isDeterministic: deterministic).encode(value)
            #expect(try CBOR.Decoder(requiresDeterministicEncoding: deterministic).decode(Everything.self, from: bytes) == value)
        }
        #expect(try CBOR.Decoder().decode(Everything.self, from: encoded) == value)
    }

    /// The key of RFC 9052's COSE_Key structure, as a passkey stores it.
    @Test func integerCodingKeys() throws {
        let key = PublicKey(type: 2, algorithm: -7, curve: 1, x: Data([1]), y: Data([2]))
        let bytes = try CBOR.Encoder(isDeterministic: true).encode(key)
        #expect(hex(bytes) == "a5" + "0102" + "0326" + "2001" + "214101" + "224102")
        #expect(try CBOR.Decoder(requiresDeterministicEncoding: true).decode(PublicKey.self, from: bytes) == key)
        #expect { try CBOR.Decoder().decode(PublicKey.self, from: ["type": 2] as CBOR) } throws: { if case DecodingError.keyNotFound = $0 { true } else { false } }
    }

    @Test func dictionaryKeys() throws {
        #expect(try item(["1": 1]) == ["1": 1]); #expect(try item([1: 1]) == [1: 1]); #expect(try item(Optional(["2": 1])) == ["2": 1])
        #expect(try CBOR.Decoder().decode([String: Int].self, from: ["1": 1, "b": 2] as CBOR) == ["1": 1, "b": 2])
        #expect(try CBOR.Decoder().decode([Int: Int].self, from: [1: 1, -5: 2] as CBOR) == [1: 1, -5: 2])
        #expect(throws: DecodingError.self) { try CBOR.Decoder().decode([Int: Int].self, from: ["a": 1] as CBOR) }
        #expect(throws: DecodingError.self) { try CBOR.Decoder().decode([String: Int].self, from: [1: 1] as CBOR) }
        #expect(throws: DecodingError.self) { try CBOR.Decoder().decode([String: Int].self, from: ["\u{e9}": 1, "e\u{301}": 2] as CBOR) }
    }

    @Test func keyStrategies() throws {
        struct Model: Codable, Equatable { var firstName = "Ada", byName = ["keepThis": 1]; }
        var encoder = CBOR.Encoder(), decoder = CBOR.Decoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase; decoder.keyDecodingStrategy = .convertFromSnakeCase
        let encoded = try item(Model(), encoder)
        #expect(encoded == ["first_name": "Ada", "by_name": ["keepThis": 1]])
        #expect(try decoder.decode(Model.self, from: encoded) == Model())
        let key = PublicKey(type: 1, algorithm: 1, curve: 1, x: Data(), y: Data())
        #expect(try decoder.decode(PublicKey.self, from: item(key, encoder)) == key)
    }

    @Test func dates() throws {
        let whole = Date(timeIntervalSince1970: 1_363_896_240), half = whole.addingTimeInterval(0.5)
        func encoded(_ strategy: CBOR.DateStrategy, _ date: Date) throws -> CBOR { var encoder = CBOR.Encoder(); encoder.dateEncodingStrategy = strategy; return try item(date, encoder) }
        func decoded(_ strategy: CBOR.DateStrategy, _ item: CBOR) throws -> Date { var decoder = CBOR.Decoder(); decoder.dateDecodingStrategy = strategy; return try decoder.decode(Date.self, from: item) }
        #expect(hex(try CBOR.Encoder().encode(whole)) == "c11a514b67b0")
        #expect(hex(try CBOR.Encoder().encode(half)) == "c1fb41d452d9ec200000")
        #expect(try encoded(.iso8601, half) == .tagged(0, "2013-03-21T20:04:00.500Z"))
        #expect(try encoded(.secondsSince1970, whole) == 1363896240)
        for strategy in [CBOR.DateStrategy.epochTime, .iso8601, .secondsSince1970] {
            #expect(try decoded(strategy, encoded(.epochTime, half)) == half); #expect(try decoded(strategy, encoded(.iso8601, half)) == half)
            #expect(try decoded(strategy, .tagged(0, "2013-03-21T20:04:00Z")) == whole)
            #expect(try decoded(strategy, .tagged(0, "2013-03-21T21:04:00+01:00")) == whole)
        }
        #expect(try decoded(.secondsSince1970, 1363896240.5) == half)
        #expect(throws: DecodingError.self) { try decoded(.epochTime, 1363896240) }
        #expect(throws: DecodingError.self) { try decoded(.epochTime, .tagged(1, "x")) }
        #expect(throws: EncodingError.self) { try encoded(.epochTime, Date(timeIntervalSince1970: .nan)) }
        let custom = CBOR.DateStrategy.custom(encode: { _ in "now" }, decode: { _ in whole })
        #expect(try encoded(custom, half) == "now"); #expect(try decoded(custom, "now") == whole)
    }

    @Test func numberConversions() throws {
        func decode<T: Decodable>(_ type: T.Type, _ item: CBOR) throws -> T { try CBOR.Decoder().decode(type, from: item) }
        #expect(try decode(Int.self, 2.0) == 2); #expect(try decode(Double.self, 2) == 2); #expect(try decode(Double.self, .tagged(4, [-1, 1])) == 0.1)
        #expect(try decode(UInt128.self, .tagged(2, .bytes([1] + [UInt8](repeating: 0, count: 15)))) == 1 << 120)
        #expect(try decode(Decimal.self, 0.1) == Decimal(string: "0.1")); #expect(try decode(Float.self, 0.1) == 0.1)
        #expect(try decode(Double.self, .float(.infinity)) == .infinity); #expect(try decode(Double.self, .float(.nan)).isNaN)
        #expect(try decode(JSONNumber.self, .tagged(4, [-2, 27315])) == number("273.15"))
        #expect(throws: DecodingError.self) { try decode(Int.self, 2.5) }; #expect(throws: DecodingError.self) { try decode(Int8.self, 200) }
        #expect(throws: DecodingError.self) { try decode(UInt.self, -1) }; #expect(throws: DecodingError.self) { try decode(Float.self, 1e300) }
        #expect(throws: DecodingError.self) { try decode(String.self, 1) }; #expect(throws: DecodingError.self) { try decode(Data.self, "a") }
        #expect(throws: DecodingError.self) { try decode(Bool.self, 1) }; #expect(throws: DecodingError.self) { try decode(Int.self, "1") }
    }

    @Test func errorsNameTheirPath() throws {
        struct Outer: Codable { var list: [Inner] }; struct Inner: Codable { var count: Int }
        do { _ = try CBOR.Decoder().decode(Outer.self, from: ["list": [["count": 1], ["count": "x"]]] as CBOR); Issue.record("Expected a failure") }
        catch DecodingError.typeMismatch(_, let context) {
            #expect(context.codingPath.map(\.stringValue) == ["list", "1", "count"]); #expect(context.debugDescription == "Expected Int, found text")
        }
    }

    @Test func containers() throws {
        let dog = Dog(); dog.name = "Bo"
        let encoded = try item(dog)
        #expect(encoded == ["good": true, "super": ["name": "Bo"]])
        #expect(try CBOR.Decoder().decode(Dog.self, from: encoded).name == "Bo")
        struct Manual: Codable, Equatable {
            var values = [1, 2]
            init() {}
            enum Key: CodingKey { case outer, inner }
            func encode(to encoder: any Encoder) throws {
                var outer = encoder.container(keyedBy: Key.self)
                var inner = outer.nestedContainer(keyedBy: Key.self, forKey: .outer), list = inner.nestedUnkeyedContainer(forKey: .inner)
                try list.encodeNil()
                var nested = list.nestedUnkeyedContainer()
                for value in values { try nested.encode(value) }
                // A second container for the same encoder continues the first.
                var again = encoder.container(keyedBy: Key.self); try again.encode("late", forKey: .inner)
            }
            init(from decoder: any Decoder) throws {
                let outer = try decoder.container(keyedBy: Key.self)
                var list = try outer.nestedContainer(keyedBy: Key.self, forKey: .outer).nestedUnkeyedContainer(forKey: .inner)
                guard try list.decodeNil() else { throw DecodingError.dataCorruptedError(in: list, debugDescription: "") }
                var nested = try list.nestedUnkeyedContainer(); values = []
                while !nested.isAtEnd { values.append(try nested.decode(Int.self)) }
            }
        }
        let manual = try item(Manual())
        #expect(manual == ["outer": ["inner": [nil, [1, 2]]], "inner": "late"])
        #expect(try CBOR.Decoder().decode(Manual.self, from: manual) == Manual())
        struct Empty: Codable, Equatable {}
        #expect(try item([Empty()]) == [[:]])
        struct Silent: Encodable { func encode(to encoder: any Encoder) throws {} }
        #expect(try item(Silent()) == [:])
        #expect(try item([Int?.none, 1]) == [nil, 1]); #expect(try item(Int?.none) == nil)
        #expect(try CBOR.Decoder().decode([Int?].self, from: [.undefined, 1] as CBOR) == [nil, 1])
    }

    @Test func aKeyEncodedTwiceKeepsItsPlaceAndTheLastValue() throws {
        struct Twice: Encodable {
            let count: Int
            func encode(to encoder: any Encoder) throws {
                var container = encoder.container(keyedBy: JSONCodingKey.self)
                for round in 0..<2 { for index in 0..<count { try container.encode(round * 100 + index, forKey: JSONCodingKey("k\(index)")) } }
            }
        }
        for count in [3, 8, 9, 30] {
            let map = try #require(try item(Twice(count: count)).mapValue)
            #expect(map.entries.map(\.key) == (0..<count).map { .text("k\($0)") })
            #expect(map.entries.map(\.value) == (0..<count).map { .integer(CBORInteger(100 + $0)) })
        }
    }

    @Test func otherCoders() throws {
        #expect(try JSON.Encoder().encodeValue(["a": 1, "b": [0.5]] as CBOR) == ["a": 1, "b": [jsonHalf]])
        #expect(throws: EncodingError.self) { try JSON.Encoder().encodeValue(CBOR.bytes([1])) }
        #expect(try JSON.Decoder().decode(CBOR.self, from: ["a": 1] as JSON) == ["a": 1])
        #expect(throws: DecodingError.self) { try CBOR.Decoder().decode(JSON.self, from: .bytes([1]) as CBOR) }
        #expect(try JSONDecoder().decode(CBOR.self, from: Data("[1,true]".utf8)) == [1, true])
    }

    @Test func userInfoAndSelfDescription() throws {
        struct Reader: Codable, Equatable {
            var note: String
            static let key = CodingUserInfoKey(rawValue: "note")!
            init(from decoder: any Decoder) throws { note = decoder.userInfo[Self.key] as? String ?? "none" }
        }
        var decoder = CBOR.Decoder(); decoder.userInfo[Reader.key] = "hello"
        #expect(try decoder.decode(Reader.self, from: 1 as CBOR).note == "hello")
        #expect(try CBOR.Decoder().decode([Int].self, from: bytes("d9d9f7820102")) == [1, 2])
    }
}
