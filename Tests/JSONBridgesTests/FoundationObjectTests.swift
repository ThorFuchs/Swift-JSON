// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import JSON
import JSONBridges

@Test func foundationGraphFromJSONSerializationKeepsKindsAndExactIntegers() throws {
    let text = #"{"b":true,"f":false,"one":1,"zero":0,"big":9007199254740993,"tenth":0.1,"s":"é","n":null,"a":[1,"x",[]],"o":{}}"#
    let graph = try JSONSerialization.jsonObject(with: Data(text.utf8))
    let value = try JSON(foundationObject: graph)
    #expect(value["b"] == true && value["f"] == false)
    #expect(value["one"] == 1 && value["zero"] == 0)
    #expect(value["big"] == 9_007_199_254_740_993)
    #expect(value["tenth"] == .number(try JSONNumber(parsing: "0.1")))
    #expect(value["s"] == "é" && value["n"] == .null)
    #expect(value["a"] == [1, "x", []] && value["o"] == [:])
    // Members are sorted by key because Foundation dictionaries have no order.
    #expect(value.objectValue?.members.map(\.key.string) == ["a", "b", "big", "f", "n", "o", "one", "s", "tenth", "zero"])
}

@Test func foundationGraphFromNativeSwiftValues() throws {
    let graph: [String: Any] = ["bool": true, "int": 1, "int8": Int8(-3), "uint64": UInt64.max,
                                "double": 0.5, "float": Float(0.1), "decimal": Decimal(string: "12.345")!,
                                "array": [1, 2] as [Int], "nested": ["k": NSNull()] as [String: Any]]
    let value = try JSON(foundationObject: graph)
    #expect(value["bool"] == true && value["int"] == 1 && value["int8"] == -3)
    #expect(value["uint64"] == .number(JSONNumber(integer: UInt64.max)))
    #expect(value["double"] == .number(try JSONNumber(parsing: "0.5")))
    #expect(value["float"] == .number(try JSONNumber(parsing: "0.1")))
    #expect(value["decimal"] == .number(try JSONNumber(parsing: "12.345")))
    #expect(value["array"] == [1, 2] && value["nested"] == ["k": .null])
    #expect(try JSON(foundationObject: NSNumber(value: true)) == true)
    #expect(try JSON(foundationObject: NSNumber(value: 1)) == 1)
    #expect(try JSON(foundationObject: NSNumber(value: 2.5)) == .number(try JSONNumber(parsing: "2.5")))
}

@Test func foundationGraphRejectsUnsupportedAndNonFiniteValues() throws {
    #expect(throws: JSONFailure.self) { try JSON(foundationObject: Date()) }
    #expect(throws: JSONFailure.self) { try JSON(foundationObject: [1: "x"] as [Int: String]) }
    #expect(throws: JSONFailure.self) { try JSON(foundationObject: Double.nan) }
    #expect(throws: JSONFailure.self) { try JSON(foundationObject: ["x": Double.infinity]) }
    var limits = JSONLimits.balanced; limits[.maxDepth] = 2
    #expect(throws: JSONFailure.self) { try JSON(foundationObject: [[[1]]], limits: limits) }
    #expect(try JSON(foundationObject: [[1]], limits: limits) == [[1]])
}

@Test func foundationObjectRoundTripsThroughJSONSerialization() throws {
    let value = try JSON.parse(#"{"i":-7,"u":18446744073709551615,"d":0.25,"dec":0.1,"b":false,"s":"x","n":null,"a":[{"k":[]}]}"#)
    let graph = try value.foundationObject()
    let dictionary = try #require(graph as? [String: Any])
    #expect(dictionary["i"] as? Int == -7)
    #expect(dictionary["u"] as? UInt64 == UInt64.max)
    #expect(dictionary["d"] as? Double == 0.25)
    #expect(dictionary["b"] as? Bool == false)
    #expect(dictionary["n"] is NSNull)
    let data = try JSONSerialization.data(withJSONObject: graph)
    #expect(try JSON.parse(data) == value)
    #expect(try JSON(foundationObject: graph) == value)
}
