// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import JSON
import JSONSchema
import JSONCodeGen

private func generate(_ schema: String, _ configure: (inout JSONSwiftOptions) -> Void = { _ in }) throws -> String {
    var options = JSONSwiftOptions(); configure(&options)
    return try JSONSwiftGenerator(options: options).source(for: JSONSchemaDocument(JSONParser().parse(schema)))
}
/// The type of the only member of an object whose member `m` has this schema.
private func memberType(_ schema: String, _ configure: (inout JSONSwiftOptions) -> Void = { _ in }) throws -> String {
    let source = try generate(#"{"type":"object","required":["m"],"properties":{"m":\#(schema)}}"#, configure)
    let line = try #require(source.split(separator: "\n").first { $0.hasPrefix("    var m: ") })
    return String(line.dropFirst(11))
}

/// Reads and writes with both decoders and compares the values, not the text.
private func roundTrip<Model: Codable & Equatable>(_ type: Model.Type, _ text: String, foundation: Bool = true) throws -> Model {
    var decoder = JSON.Decoder(), encoder = JSON.Encoder()
    decoder.dateDecodingStrategy = .iso8601; encoder.dateEncodingStrategy = .iso8601
    let model = try decoder.decode(type, from: Array(text.utf8))
    let written = try encoder.encode(model)
    // The encoder always writes milliseconds.
    let plain = String(decoding: written, as: UTF8.self).replacingOccurrences(of: ".000Z", with: "Z")
    let isSame = try JSONParser().parse(plain).matchesIgnoringOrder(JSONParser().parse(text))
    #expect(isSame, "\(plain)")
    guard foundation else { return model }
    let foundationDecoder = JSONDecoder(), foundationEncoder = JSONEncoder()
    foundationDecoder.dateDecodingStrategy = .iso8601; foundationEncoder.dateEncodingStrategy = .iso8601
    #expect(try foundationDecoder.decode(type, from: Data(text.utf8)) == model)
    #expect(try foundationDecoder.decode(type, from: foundationEncoder.encode(model)) == model)
    return model
}
private extension JSON {
    func matchesIgnoringOrder(_ other: JSON) -> Bool {
        switch (self, other) {
        case (.object(let a), .object(let b)): a.count == b.count && a.allSatisfy { member in b[member.key.string].map { member.value.matchesIgnoringOrder($0) } ?? false }
        case (.array(let a), .array(let b)): a.count == b.count && zip(a, b).allSatisfy { $0.matchesIgnoringOrder($1) }
        default: self == other
        }
    }
}

@Test func generatedOrderRoundTrips() throws {
    let order = try roundTrip(Order.self, #"""
        {"id":"6F9619FF-8B86-D011-B42D-00CF4FC964FF","placed_at":"2026-12-25T20:49:54Z","customer":{"name":"Ada","homepage":"https://a.test/x","addresses":[{"street":"S 1","city":"C"}]},
         "billing_address":{"street":"S 2","city":"C","zip":"1"},"lines":[{"sku":"a","quantity":2,"price":9.95,"discounts":[0.5,null]}],"total":19.9,"status":"in-transit","previous_status":"open",
         "notes":"n","labels":{"a b":"c"},"gift":true}
        """#)
    #expect(order.status == .inTransit && order.lines[0].price == Decimal(string: "9.95") && order.lines[0].discounts == [Decimal(string: "0.5"), nil])
    #expect(order.customer.addresses?.first?.zip == nil && order.billingAddress?.zip == "1" && order.placedAt == Date(timeIntervalSince1970: 1_798_231_794))
    // A null member and a missing one are both nil.
    let sparse = try JSON.Decoder().decode(Order.Customer.self, from: Array(#"{"name":"x","homepage":null}"#.utf8))
    #expect(sparse == Order.Customer(name: "x"))
}

@Test func generatedPublicTypesHaveInitializers() throws {
    let account = PublicAccount(userId: 7, balance: 1.5, history: [.init(kind: .credit, amount: 1.5), .init(kind: .debit)])
    #expect(try roundTrip(PublicAccount.self, #"{"user_id":7,"balance":1.5,"history":[{"kind":"credit","amount":1.5},{"kind":"debit"}]}"#) == account)
}

@Test func hostileNamesStayData() throws {
    let model = try roundTrip(HostileNames.self, #"""
        {"class":1,"self":2,"init":3,"hashValue":4,"Type":{"Protocol":"p"},"":5,"1st":6,"a-b":7,"a_b":8,"a b":9,"\") }; fatalError(\"":10,"\\(1)":11,"line\nbreak":12,"\ud83c\udf89":13,
         "\u540d\u524d":"n","cafe\u0301":"c","string":{"date":{"x":1}},"codingKeys":[{"HTTPServerURL":"h","userID":"u"}],"choice":"a\nb","hostileNames":{"hostileNames":true}}
        """#)
    #expect(model.aB == 7 && model.aB2 == 8 && model.aB3 == 9 && model.fatalError == 10 && model.codingKeys?[0].httpServerURL == "h" && model.choice == .aB)
    // A key keeps its scalars, also where the identifier is only canonically equivalent.
    let keys = try JSON.Encoder().encode(model)
    #expect(try JSONParser().parse(keys).objectValue?.contains { $0.key.string.unicodeScalars.elementsEqual("cafe\u{301}".unicodeScalars) } == true)
}

@Test func recursiveAndLooseTypesRoundTrip() throws {
    let tree = try roundTrip(TreeNode.self, #"{"name":"a","children":[{"name":"b","children":[]}],"parent":{"name":"p"},"links":{"l":{"to":{"name":"c"},"weight":2}},"main":{"to":{"name":"d"}}}"#)
    #expect(tree.children?[0].name == "b" && tree.links?["l"]?.weight == 2 && tree.parent?.objectValue?["name"] == "p")
    let loose = try roundTrip(Loose.self, #"{"id":"x","any":[1],"mixed":1,"choice":true,"exact":0.1234567890123456789012345678901234567890123,"large":18446744073709551615,"list":[1,"a"],"pair":[1,"a"],"free":{"a":1}}"#, foundation: false)
    #expect(loose.exact?.description == "0.1234567890123456789012345678901234567890123" && loose.id == "x")
    // Foundation's coders know no exact numbers, but they carry those a Double holds.
    _ = try roundTrip(Loose.self, #"{"id":"x","any":[1],"mixed":1,"exact":0.5,"large":12}"#)
    #expect(try roundTrip(Matrix.self, #"[[{"x":1.5}],[]]"#)?[0][0].x == 1.5)
}

@Test func typesFollowTheSchema() throws {
    for (schema, type) in [
        (#"{"type":"integer"}"#, "Int"), (#"{"type":"integer","minimum":0,"maximum":9223372036854775807}"#, "Int"), (#"{"type":"integer","maximum":9223372036854775808}"#, "Decimal"),
        (#"{"type":"number"}"#, "Decimal"), (#"{"type":["integer","number","null"]}"#, "Decimal?"), (#"{"type":"boolean"}"#, "Bool"), (#"{"type":"null"}"#, "JSON?"),
        (#"{"type":"string","format":"date-time"}"#, "Date"), (#"{"type":"string","format":"date"}"#, "String"), (#"{"type":"string","format":"uuid"}"#, "UUID"),
        (#"{"type":["array","null"],"items":{"type":["string","null"]}}"#, "[String?]?"), (#"{"items":{"type":"string"}}"#, "[String]"), (#"{"type":"array","items":false}"#, "[JSON]"),
        (#"{"type":"object","additionalProperties":{"type":"array","items":{"type":"integer"}}}"#, "[String: [Int]]"), (#"{"type":"object","additionalProperties":false}"#, "[String: JSON]"),
        (#"{"properties":{"x":true}}"#, "M"), (#"{"const":"only"}"#, "M"), (#"{"enum":["a",null]}"#, "M?"), (#"{"type":"string","enum":["a",null]}"#, "M"),
        (#"{"enum":["\u00e9","e\u0301"]}"#, "String"), (#"{"oneOf":[{"type":"null"},{"type":"integer"}]}"#, "Int?"), (#"{"allOf":[{"type":"integer"}]}"#, "Int"),
        (#"{"anyOf":[{"type":"integer"},{"type":"string"}]}"#, "JSON"), (#"{"type":["string","integer"]}"#, "JSON"), ("{}", "JSON"), ("true", "JSON")] {
        #expect(try memberType(schema) == type, "\(schema)")
    }
    #expect(try memberType(#"{"type":"number"}"#) { $0.numbers = .double } == "Double")
    #expect(try memberType(#"{"type":"integer","minimum":-9223372036854775809}"#) { $0.numbers = .jsonNumber } == "JSONNumber")
    #expect(try memberType(#"{"type":"string","format":"date-time"}"#) { $0.usesFormatTypes = false } == "String")
}

@Test func namesFollowSwiftStyle() throws {
    let expected = ["first_name": "firstName", "first-name": "firstName2", "URL": "url", "URLs": "urls", "userIDs": "userIDs", "HTTPServerURL": "httpServerURL", "XMLHttpRequest": "xmlHttpRequest",
                    "Name": "name", "$ref": "ref", "@type": "type", "x1y2": "x1y2", "ALL_CAPS": "allCAPS"]
    let keys = ["first_name", "first-name", "URL", "URLs", "userIDs", "HTTPServerURL", "XMLHttpRequest", "Name", "$ref", "@type", "x1y2", "ALL_CAPS"]
    let source = try generate(#"{"type":"object","properties":{\#(keys.map { "\"\($0)\":{\"type\":\"integer\"}" }.joined(separator: ","))}}"#)
    for key in keys { #expect(source.contains("    var \(expected[key]!): Int?\n"), "\(key)") }
    for (key, element) in [("addresses", "Address"), ("categories", "Category"), ("boxes", "Box"), ("children", "Child"), ("status", "StatusItem"), ("item", "Item"), ("series", "SeriesItem"), ("movies", "Movie"), ("names", "Name")] {
        #expect(try generate(#"{"type":"object","properties":{"\#(key)":{"type":"array","items":{"type":"object","properties":{"x":true}}}}}"#).contains("    var \(key): [\(element)]?\n"), "\(key)")
    }
}

@Test func refusesWhatItCannotRead() throws {
    for name in ["", "class", "1a", "a b", "String", "JSON", "A.B", "`A`", "_", "A\n"] {
        #expect(throws: JSONFailure(.configuration, code: .invalidOperation), "\(name)") { try generate("{}") { $0.rootName = name } }
    }
    #expect(try generate(#"{"type":"string"}"#) { $0.rootName = "Größe" }.contains("typealias Größe = String"))
    // The schema compiler decides what a schema is, and other documents are not loaded.
    #expect(throws: (any Error).self) { try generate(#"{"type":"text"}"#) }
    #expect(throws: (any Error).self) { try generate(#"{"$ref":"https://a.test/other.json"}"#) }
}

@Test func generationIsBounded() throws {
    let schema = #"{"type":"object","properties":{"a":{"type":"object","properties":{"b":{"type":"string"}}}}}"#
    #expect(try generate(schema) == generate(schema))
    #expect(throws: JSONFailure.self) { try generate(schema) { $0.limits[.outputBytes] = 60 } }
    #expect(throws: JSONFailure.self) { try generate(schema) { $0.limits[.workUnits] = 50 } }
    // Cycles through plain references end.
    #expect(try generate(##"{"$ref":"#/$defs/a","$defs":{"a":{"type":"array","items":{"$ref":"#/$defs/a"}}}}"##).contains("the schema contains itself"))
}

@Test func deepNestingEndsInAnyValue() throws {
    var objects = JSON.object(["type": "integer"]), arrays = objects
    for _ in 0..<60 {
        objects = .object(["type": "object", "properties": .object(["a": objects])])
        arrays = .object(["type": "array", "items": arrays])
    }
    let types = try JSONSwiftGenerator().source(for: JSONSchemaDocument(objects))
    #expect(types.components(separatedBy: "struct ").count == 33 && types.contains("/// Any JSON value: the schema nests deeper than 32 levels.\n"))
    let list = try JSONSwiftGenerator().source(for: JSONSchemaDocument(arrays))
    #expect(list.contains("typealias Root = " + String(repeating: "[", count: 32) + "JSON]"))
}

@Test func inferredSchemasDecodeTheirSamples() throws {
    // The schema of data without a schema is the usual input.
    let records = try JSONParser().parse(#"[{"id":1,"user_name":"a","score":1.5},{"id":2,"user_name":null,"tags":["x"]}]"#).arrayValue ?? []
    var options = JSONSwiftOptions(rootName: "Player"); options.numbers = .double
    #expect(try JSONSwiftGenerator(options: options).source(for: JSONSchemaInference.infer(from: records)) == """
        // Generated by Swift-JSON from a JSON Schema.

        struct Player: Codable, Hashable, Sendable {
            var id: Int
            var userName: String?
            var score: Double?
            var tags: [String]?

            private enum CodingKeys: String, CodingKey {
                case id
                case userName = "user_name"
                case score
                case tags
            }
        }

        """)
}
