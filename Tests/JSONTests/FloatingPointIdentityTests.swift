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
