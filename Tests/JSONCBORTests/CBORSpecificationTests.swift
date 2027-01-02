// SPDX-License-Identifier: Apache-2.0
// Encoded examples: RFC 8949, Appendix A (table 6), sections 3.4 and 4.2.1.
import Testing
import JSON
import JSONCBOR

/// One row of table 6. `rewritten` is the preferred encoding when the row uses another one.
struct SpecificationExample: Sendable, CustomTestStringConvertible {
    let encoded: String, value: CBOR, notation: String, rewritten: String?
    init(_ encoded: String, _ value: CBOR, _ notation: String, rewritten: String? = nil) {
        self.encoded = encoded; self.value = value; self.notation = notation; self.rewritten = rewritten
    }
    var testDescription: String { encoded }
}
private let oneToTwentyFive = CBOR.array((1...25).map { .integer(CBORInteger($0)) })
private let oneToTwentyFiveText = "[" + (1...25).map(String.init).joined(separator: ", ") + "]"
private let twoToThe64 = CBOR.bytes([1, 0, 0, 0, 0, 0, 0, 0, 0])

let specificationExamples: [SpecificationExample] = [
    .init("00", 0, "0"), .init("01", 1, "1"), .init("0a", 10, "10"), .init("17", 23, "23"),
    .init("1818", 24, "24"), .init("1819", 25, "25"), .init("1864", 100, "100"), .init("1903e8", 1000, "1000"),
    .init("1a000f4240", 1_000_000, "1000000"), .init("1b000000e8d4a51000", 1_000_000_000_000, "1000000000000"),
    .init("1bffffffffffffffff", .integer(CBORInteger(UInt64.max)), "18446744073709551615"),
    .init("c249010000000000000000", .tagged(2, twoToThe64), "2(h'010000000000000000')"),
    .init("3bffffffffffffffff", .integer(CBORInteger(exactly: -1 - Int128(UInt64.max))!), "-18446744073709551616"),
    .init("c349010000000000000000", .tagged(3, twoToThe64), "3(h'010000000000000000')"),
    .init("20", -1, "-1"), .init("29", -10, "-10"), .init("3863", -100, "-100"), .init("3903e7", -1000, "-1000"),
    .init("f90000", 0.0, "0.0"), .init("f98000", -0.0, "-0.0"), .init("f93c00", 1.0, "1.0"),
    .init("fb3ff199999999999a", 1.1, "1.1"), .init("f93e00", 1.5, "1.5"), .init("f97bff", 65504.0, "65504.0"),
    .init("fa47c35000", 100000.0, "100000.0"), .init("fa7f7fffff", 3.4028234663852886e+38, "3.4028234663852886e+38"),
    .init("fb7e37e43c8800759c", 1.0e+300, "1e+300"), .init("f90001", 5.960464477539063e-8, "5.960464477539063e-08"),
    .init("f90400", 0.00006103515625, "6.103515625e-05"), .init("f9c400", -4.0, "-4.0"),
    .init("fbc010666666666666", -4.1, "-4.1"),
    .init("f97c00", .float(.infinity), "Infinity"), .init("f97e00", .float(.nan), "NaN"), .init("f9fc00", .float(-.infinity), "-Infinity"),
    .init("fa7f800000", .float(.infinity), "Infinity", rewritten: "f97c00"),
    .init("fa7fc00000", .float(.nan), "NaN", rewritten: "f97e00"),
    .init("faff800000", .float(-.infinity), "-Infinity", rewritten: "f9fc00"),
    .init("fb7ff0000000000000", .float(.infinity), "Infinity", rewritten: "f97c00"),
    .init("fb7ff8000000000000", .float(.nan), "NaN", rewritten: "f97e00"),
    .init("fbfff0000000000000", .float(-.infinity), "-Infinity", rewritten: "f9fc00"),
    .init("f4", false, "false"), .init("f5", true, "true"), .init("f6", nil, "null"), .init("f7", .undefined, "undefined"),
    .init("f0", .simple(CBORSimpleValue(rawValue: 16)!), "simple(16)"),
    .init("f8ff", .simple(CBORSimpleValue(rawValue: 255)!), "simple(255)"),
    .init("c074323031332d30332d32315432303a30343a30305a", .tagged(0, "2013-03-21T20:04:00Z"), #"0("2013-03-21T20:04:00Z")"#),
    .init("c11a514b67b0", .tagged(1, 1363896240), "1(1363896240)"),
    .init("c1fb41d452d9ec200000", .tagged(1, 1363896240.5), "1(1363896240.5)"),
    .init("d74401020304", .tagged(23, .bytes([1, 2, 3, 4])), "23(h'01020304')"),
    .init("d818456449455446", .tagged(24, .bytes(Array("dIETF".utf8))), "24(h'6449455446')"),
    .init("d82076687474703a2f2f7777772e6578616d706c652e636f6d", .tagged(32, "http://www.example.com"), #"32("http://www.example.com")"#),
    .init("40", .bytes([]), "h''"), .init("4401020304", .bytes([1, 2, 3, 4]), "h'01020304'"),
    .init("60", "", #""""#), .init("6161", "a", #""a""#), .init("6449455446", "IETF", #""IETF""#),
    .init("62225c", "\"\\", #""\"\\""#), .init("62c3bc", "\u{fc}", "\"\u{fc}\""),
    .init("63e6b0b4", "\u{6c34}", "\"\u{6c34}\""), .init("64f0908591", "\u{10151}", "\"\u{10151}\""),
    .init("80", [], "[]"), .init("83010203", [1, 2, 3], "[1, 2, 3]"),
    .init("8301820203820405", [1, [2, 3], [4, 5]], "[1, [2, 3], [4, 5]]"),
    .init("98190102030405060708090a0b0c0d0e0f101112131415161718181819", oneToTwentyFive, oneToTwentyFiveText),
    .init("a0", [:], "{}"), .init("a201020304", [1: 2, 3: 4], "{1: 2, 3: 4}"),
    .init("a26161016162820203", ["a": 1, "b": [2, 3]], #"{"a": 1, "b": [2, 3]}"#),
    .init("826161a161626163", ["a", ["b": "c"]], #"["a", {"b": "c"}]"#),
    .init("a56161614161626142616361436164614461656145", ["a": "A", "b": "B", "c": "C", "d": "D", "e": "E"],
          #"{"a": "A", "b": "B", "c": "C", "d": "D", "e": "E"}"#),
    .init("5f42010243030405ff", .bytes([1, 2, 3, 4, 5]), "h'0102030405'", rewritten: "450102030405"),
    .init("7f657374726561646d696e67ff", "streaming", #""streaming""#, rewritten: "6973747265616d696e67"),
    .init("9fff", [], "[]", rewritten: "80"),
    .init("9f018202039f0405ffff", [1, [2, 3], [4, 5]], "[1, [2, 3], [4, 5]]", rewritten: "8301820203820405"),
    .init("9f01820203820405ff", [1, [2, 3], [4, 5]], "[1, [2, 3], [4, 5]]", rewritten: "8301820203820405"),
    .init("83018202039f0405ff", [1, [2, 3], [4, 5]], "[1, [2, 3], [4, 5]]", rewritten: "8301820203820405"),
    .init("83019f0203ff820405", [1, [2, 3], [4, 5]], "[1, [2, 3], [4, 5]]", rewritten: "8301820203820405"),
    .init("9f0102030405060708090a0b0c0d0e0f101112131415161718181819ff", oneToTwentyFive, oneToTwentyFiveText,
          rewritten: "98190102030405060708090a0b0c0d0e0f101112131415161718181819"),
    .init("bf61610161629f0203ffff", ["a": 1, "b": [2, 3]], #"{"a": 1, "b": [2, 3]}"#, rewritten: "a26161016162820203"),
    .init("826161bf61626163ff", ["a", ["b": "c"]], #"["a", {"b": "c"}]"#, rewritten: "826161a161626163"),
    .init("bf6346756ef563416d7421ff", ["Fun": true, "Amt": -2], #"{"Fun": true, "Amt": -2}"#, rewritten: "a26346756ef563416d7421")
]

@Suite struct CBORSpecificationTests {
    @Test func tableIsComplete() { #expect(specificationExamples.count == 81) }

    @Test(arguments: specificationExamples)
    func example(_ example: SpecificationExample) throws {
        let item = try CBOR.parse(bytes(example.encoded))
        #expect(item == example.value)
        #expect(item.hashValue == example.value.hashValue)
        #expect(item.description == example.notation)
        let written = try item.encoded()
        #expect(hex(written) == example.rewritten ?? example.encoded)
        // Each row is deterministic exactly when it is the shortest definite form with sorted keys.
        let deterministic = hex(try item.encoded(options: .deterministic))
        #expect((readFailure(example.encoded, .deterministic) == nil) == (deterministic == example.encoded))
        #expect(try CBOR.parse(bytes(deterministic), options: .deterministic) == item)
    }

    @Test func negativeZeroKeepsItsSign() throws {
        #expect(try CBOR.parse(bytes("f98000")).floatValue?.sign == .minus)
    }

    /// The rows for bignums give their numeric value (table 6), and section 3.4.4 has 273.15 and 1.5.
    @Test(arguments: [
        ("c249010000000000000000", "18446744073709551616"), ("c349010000000000000000", "-18446744073709551617"),
        ("3bffffffffffffffff", "-18446744073709551616"), ("c48221196ab3", "273.15"), ("c5822003", "1.5"),
        ("fb3ff199999999999a", "1.1"), ("f90001", "5.960464477539063e-8"), ("d9d9f7 1864", "100")
    ])
    func exactNumbers(_ encoded: String, _ expected: String) throws {
        #expect(try CBOR.parse(bytes(encoded)).number == number(expected))
    }

    /// The key order of section 4.2.1.
    @Test func deterministicKeyOrder() throws {
        let map: CBOR = [false: 8, [-1]: 7, [100]: 6, "aa": 5, "z": 4, -1: 3, 100: 2, 10: 1]
        let written = try map.encoded(options: .deterministic)
        #expect(hex(written) == "a8" + "0a01" + "186402" + "2003" + "617a04" + "62616105" + "81186406" + "812007" + "f408")
        #expect(try CBOR.parse(written, options: .deterministic) == map)
        #expect(readFailure(hex(try map.encoded()), .deterministic)?.code == .nondeterministicCBOR)
    }
}
