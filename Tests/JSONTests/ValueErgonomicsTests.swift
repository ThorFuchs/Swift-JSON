// SPDX-License-Identifier: Apache-2.0
import JSON
import Testing

@Test func ergonomicsDictionaryLiteralKeepsOrderAndExactValues() throws {
    let user: JSON = ["name": "Ada", "age": 36, "admin": true, "tags": ["math", "engines"], "note": nil]
    let parsed = try JSONParser().parse(#"{"name":"Ada","age":36,"admin":true,"tags":["math","engines"],"note":null}"#)
    #expect(user == parsed)
    #expect(user.objectValue?.members.map(\.key.string) == ["name", "age", "admin", "tags", "note"])
    let object: JSONObject = ["é": 1, "e\u{301}": 2]
    #expect(object.count == 2)
    #expect(try JSONObject().isEmpty)
    let empty: JSON = [:]
    #expect(empty == .object(try JSONObject()))
}

@Test func ergonomicsSubscriptsChainAndReturnNilOutsideTheShape() throws {
    let json: JSON = ["items": [["name": "first"], ["name": "second"]], "missing": nil]
    #expect(json["items"]?[1]?["name"] == "second")
    #expect(json["items"]?[2] == nil)
    #expect(json["items"]?[-1] == nil)
    #expect(json["nope"] == nil)
    #expect(json["missing"] == .null)
    #expect(json[0] == nil)
    #expect(JSON.string("x")["a"] == nil)
    #expect(json[pointer: "/items/0/name"] == "first")
    #expect(json[pointer: ""] == json)
    #expect(json[pointer: "/items/9"] == nil)
}

@Test func ergonomicsDescriptionsAreCompactExactJSON() throws {
    let value = try JSONParser().parse(#"{"b":1.50,"a":[true,null,"x\"y"]}"#)
    #expect(value.description == #"{"b":1.50,"a":[true,null,"x\"y"]}"#)
    #expect("\(value)" == value.description)
    #expect(try #require(value.objectValue).description == value.description)
    #expect(try JSONNumber(parsing: "1.0e2").description == "1.0e2")
    #expect(JSONNumber(integer: -7).description == "-7")
    let pointer: JSONPointer = "/a~1b/0"
    #expect(pointer.description == "/a~1b/0")
    #expect(pointer.tokens.map(\.string) == ["a/b", "0"])
}

@Test func ergonomicsNumberOrderingIsExactDecimal() throws {
    func n(_ text: String) throws -> JSONNumber { try JSONNumber(parsing: text) }
    let one = try n("1"), onePointZero = try n("1.0"), negativeZero = try n("-0"), zero = try n("0")
    #expect(onePointZero == one)
    #expect(!(onePointZero < one) && !(one < onePointZero))
    #expect(negativeZero == zero && !(negativeZero < zero) && !(zero < negativeZero))
    #expect(try n("0.1") < n("0.10000000000000000001"))
    #expect(try n("-2") < n("-1.5"))
    #expect(try n("-1e-400") < zero)
    #expect(try zero < n("1e-400"))
    #expect(try n("9e999") > n("1e999"))
    #expect(try n("-9e999") < n("-1e999"))
    let sorted = try [n("3"), n("-1"), n("2.5"), zero].sorted()
    #expect(sorted.map(\.description) == ["-1", "0", "2.5", "3"])
}

@Test func ergonomicsIntAndDoubleReads() throws {
    let json: JSON = ["count": 3, "ratio": try .number(JSONNumber(parsing: "0.1")), "big": try .number(JSONNumber(parsing: "1e30"))]
    #expect(json["count"]?.intValue == 3)
    #expect(json["count"]?.doubleValue == 3)
    #expect(json["ratio"]?.intValue == nil)
    #expect(json["ratio"]?.doubleValue == 0.1)
    #expect(json["big"]?.intValue == nil)
    #expect(json["big"]?.doubleValue == 1e30)
    #expect(JSON.string("3").intValue == nil)
    #expect(try JSON.number(JSONNumber(parsing: "2.0")).intValue == 2)
}
