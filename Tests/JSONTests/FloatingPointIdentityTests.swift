// SPDX-License-Identifier: Apache-2.0
import Testing
import JSON

/// `JSONNumber.isFloatingPoint`: a number built from a Double or Float, or parsed
/// from a token with a fraction or exponent, keeps its floating-point identity.
/// Template engines (Liquid) print `2.0` for such a value and `2` for an integer.

private struct Price: Codable, Equatable {
    var amount: Double
    var ratio: Float
    var count: Int
}

/// Captures a number exactly as the native decoder hands it over.
private struct NumberBox: Decodable {
    var number: JSONNumber
    init(from decoder: any Decoder) throws {
        number = try decoder.singleValueContainer().decode(JSONNumber.self)
    }
}

private func number(_ value: JSON) throws -> JSONNumber {
    guard case .number(let number) = value else { throw JSONFailure(.conversion, code: .inexactConversion) }
    return number
}

@Test func encodedDoubleKeepsFloatingPointIdentity() throws {
    let two = try number(JSONValueEncoder().encode(2.0))
    #expect(two.isFloatingPoint)
    #expect(two.isInteger)
    #expect(two == 2)
    #expect(try number(JSONValueEncoder().encode(Float(2))).isFloatingPoint)
    #expect(try number(JSONValueEncoder().encode(0.1)).isFloatingPoint)
    #expect(try number(JSONValueEncoder().encode(Float(0.1))).isFloatingPoint)
    #expect(try number(JSONValueEncoder().encode(-0.0)).isFloatingPoint)
    #expect(try !number(JSONValueEncoder().encode(2)).isFloatingPoint)
    #expect(try !number(JSONValueEncoder().encode(UInt8(2))).isFloatingPoint)
}

@Test func floatingPointIdentitySurvivesTheValueRoundTrip() throws {
    let value = try JSONValueEncoder().encode(Price(amount: 2.0, ratio: 3, count: 4))
    let amount = try number(value["amount"] ?? .null)
    let ratio = try number(value["ratio"] ?? .null)
    let count = try number(value["count"] ?? .null)
    #expect(amount.isFloatingPoint && ratio.isFloatingPoint && !count.isFloatingPoint)

    // JSON value -> native decoder -> JSONNumber keeps the mark.
    #expect(try JSONValueDecoder().decode(NumberBox.self, from: value["amount"] ?? .null).number.isFloatingPoint)
    #expect(try !JSONValueDecoder().decode(NumberBox.self, from: value["count"] ?? .null).number.isFloatingPoint)
    // JSONNumber -> native encoder -> JSON value keeps it too.
    #expect(try number(JSONValueEncoder().encode(amount)).isFloatingPoint)
    #expect(try JSONValueDecoder().decode(Price.self, from: value) == Price(amount: 2.0, ratio: 3, count: 4))
}

@Test func floatingPointIdentityDoesNotChangeEqualityHashingOrSpelling() throws {
    let encoded = try number(JSONValueEncoder().encode(2.0))
    let integer = JSONNumber(integer: 2)
    #expect(encoded == integer)
    #expect(Set([encoded, integer]).count == 1)
    #expect(encoded.originalLexeme == nil)
    #expect(try encoded.numericText() == "2")
    #expect(try JSONWriter().writeString(JSONValueEncoder().encode(Price(amount: 2.0, ratio: 0.5, count: 4)))
        == #"{"amount":2,"ratio":0.5,"count":4}"#)
}

@Test func parsedTokensWithFractionOrExponentAreFloatingPoint() throws {
    let document = try JSONParser().parse(#"[2, 2.0, -0.5, 1e3, 1E-2, 0, -7]"#)
    guard case .array(let values) = document else { Issue.record("array expected"); return }
    #expect(try values.map { try number($0).isFloatingPoint } == [false, true, true, true, true, false, false])
    #expect(try JSONNumber(parsing: "2.50").isFloatingPoint)
    #expect(try !JSONNumber(parsing: "250").isFloatingPoint)
    // Writing and parsing again follows the written spelling: Double 2.0 is written `2`.
    let reparsed = try JSONParser().parse(JSONWriter().writeString(JSONValueEncoder().encode(2.0)))
    #expect(try !number(reparsed).isFloatingPoint)
}

@Test func fromFiniteDoubleIsFloatingPoint() throws {
    #expect(try JSONNumber.fromFiniteDouble(2).isFloatingPoint)
    #expect(try JSONNumber.fromFiniteDouble(2).originalLexeme == "2.0")
}

@Test func integersDoublesAndFloatsWithTheSameValueDifferOnlyInTheMark() throws {
    let int = try number(JSONValueEncoder().encode(2))
    let double = try number(JSONValueEncoder().encode(2.0))
    let float = try number(JSONValueEncoder().encode(Float(2)))
    #expect(!int.isFloatingPoint && double.isFloatingPoint && float.isFloatingPoint)
    #expect(int == double && double == float)
    #expect(Set([int, double, float]).count == 1)
    #expect(try [int, double, float].map { try $0.numericText() } == ["2", "2", "2"])
    #expect(double.originalLexeme == nil)
    #expect(float.originalLexeme == "2.0")
}

@Test func negativeZeroKeepsItsSignInTheLexeme() throws {
    let double = try number(JSONValueEncoder().encode(-0.0))
    let float = try number(JSONValueEncoder().encode(Float(-0.0)))
    for zero in [double, float] {
        #expect(zero.isFloatingPoint)
        #expect(zero.isZero)
        #expect(zero.originalLexeme == "-0.0")
        #expect(zero == JSONNumber(integer: 0))
        #expect(try zero.numericText() == "0")
        #expect(try zero.numericText(style: .preserved) == "-0.0")
    }
    #expect(try number(JSONValueEncoder().encode(0.0)).originalLexeme == nil)
    // The sign survives the value tree and the native decoder.
    let value = try JSONValueEncoder().encode(Price(amount: -0.0, ratio: -0.0, count: 0))
    let decoded = try JSONValueDecoder().decode(Price.self, from: value)
    #expect(decoded.amount.sign == .minus && decoded.ratio.sign == .minus && decoded.count == 0)
    #expect(try JSONValueDecoder().decode(NumberBox.self, from: value["amount"] ?? .null).number.originalLexeme == "-0.0")
}

@Test func exponentsAndLargeMagnitudesKeepTheMark() throws {
    let cases: [(Double, String)] = [(1e20, "100000000000000000000"), (1e21, "1e+21"), (1e22, "1e+22"), (1e-7, "1e-7"),
                                     (1.5e300, "1.5e+300"), (9007199254740993, "9007199254740992"),
                                     (-123.25, "-123.25"), (5e-324, "5e-324")]
    for (value, text) in cases {
        let encoded = try number(JSONValueEncoder().encode(value))
        #expect(encoded.isFloatingPoint, "\(value)")
        #expect(try encoded.numericText() == text, "\(value)")
        #expect(try Double(jsonNumber: encoded, policy: .rounded) == value, "\(value)")
    }
    #expect(try !number(JSONValueEncoder().encode(Int64.max)).isFloatingPoint)
    #expect(try !number(JSONValueEncoder().encode(UInt64.max)).isFloatingPoint)
    #expect(try !JSONNumber(parsing: "123456789012345678901234567890").isFloatingPoint)
    #expect(try JSONNumber(parsing: "1234567890123456789012345678.0").isFloatingPoint)
}

@Test func describedValuesShowTheFloatingPointSpellingOnlyWhereALexemeExists() throws {
    let value = try JSONValueEncoder().encode([2.0, -0.0])
    #expect(try JSONWriter().writeString(value) == "[2,0]")
    #expect(try JSONWriter(options: .init(numberStyle: .preserved)).writeString(value) == "[2,-0.0]")
    let reparsed = try JSONParser().parse(JSONWriter(options: .init(numberStyle: .preserved)).writeString(value))
    guard case .array(let numbers) = reparsed else { Issue.record("array expected"); return }
    #expect(try numbers.map { try number($0).isFloatingPoint } == [false, true])
}

@Test func parsedNegativeZeroDecodesToNegativeZeroLikeFoundation() throws {
    let text = "[-0.0, -0, 0, 0.0, -1e-400]"
    let expected: [FloatingPointSign] = [.minus, .minus, .plus, .plus, .minus]
    let value = try JSONParser().parse(text)
    #expect(try JSONValueDecoder().decode([Double].self, from: value).map(\.sign) == expected)
    #expect(try JSONValueDecoder().decode([Float].self, from: value).map(\.sign) == expected)
    #expect(try JSONParser().decode([Double].self, from: Array(text.utf8)).map(\.sign) == expected)
    #expect(try JSON.decode([Double].self, from: Array(text.utf8)).map(\.sign) == expected)
    #expect(try JSON.decode(Double.self, from: Array("-0".utf8)).sign == .minus)
}
