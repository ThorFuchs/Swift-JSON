// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import JSON
import JSONSchema
import JSONCodeGen

/// One schema whose generated source is committed in `Golden`, where it is compiled with
/// these tests. A root name that equals the file name keeps the files apart.
struct GoldenCase: Sendable, CustomTestStringConvertible {
    let name: String
    let schema: String
    var access = JSONSwiftOptions.Access.internal
    var numbers = JSONSwiftOptions.NumberType.decimal
    var usesFormatTypes = true
    var testDescription: String { name }

    var file: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Golden/\(name).swift") }
    func source() throws -> String {
        var options = JSONSwiftOptions(rootName: name)
        options.access = access; options.numbers = numbers; options.usesFormatTypes = usesFormatTypes
        return try JSONSwiftGenerator(options: options).source(for: JSONSchemaDocument(JSONParser().parse(schema)))
    }
}

let goldenCases: [GoldenCase] = [
    GoldenCase(name: "Order", schema: #"""
        {"type":"object","description":"One order.","required":["id","placed_at","customer","lines","total","status","notes"],"properties":{
          "id":{"type":"string","format":"uuid"},
          "placed_at":{"type":"string","format":"date-time","description":"When the customer paid."},
          "customer":{"type":"object","description":"Who ordered.","required":["name"],"properties":{
            "name":{"type":"string"},"homepage":{"type":"string","format":"uri"},"addresses":{"type":"array","items":{"$ref":"#/$defs/postal-address"}}}},
          "billing_address":{"$ref":"#/$defs/postal-address","description":"The first address when missing."},
          "lines":{"type":"array","items":{"type":"object","required":["sku","quantity","price"],"properties":{
            "sku":{"type":"string"},"quantity":{"type":"integer","minimum":1},"price":{"type":"number"},"discounts":{"type":"array","items":{"type":["number","null"]}}}}},
          "total":{"type":"number"},
          "status":{"enum":["open","in-transit","delivered"]},
          "previous_status":{"type":["string","null"],"enum":["open","in-transit",null]},
          "notes":{"type":["string","null"]},
          "labels":{"type":"object","additionalProperties":{"type":"string"}},
          "gift":{"anyOf":[{"type":"boolean"},{"type":"null"}]}},
         "$defs":{"postal-address":{"type":"object","required":["street","city"],"properties":{"street":{"type":"string"},"city":{"type":"string"},"zip":{"type":"string"}}}}}
        """#),
    GoldenCase(name: "PublicAccount", schema: #"""
        {"type":"object","required":["user_id","balance","history"],"properties":{
          "user_id":{"type":"integer"},"balance":{"type":"number"},"nickname":{"type":"string"},
          "since":{"type":"string","format":"date-time"},
          "history":{"type":"array","items":{"type":"object","required":["kind"],"properties":{"kind":{"enum":["credit","debit"]},"amount":{"type":"number"}}}}}}
        """#, access: .public, numbers: .double, usesFormatTypes: false),
    GoldenCase(name: "HostileNames", schema: #"""
        {"type":"object","description":"First line\n*/ } fatalError(\"no\")\r\u2028second line","required":["class","self","","1st"],"properties":{
          "class":{"type":"integer"},"self":{"type":"integer"},"init":{"type":"integer"},"hashValue":{"type":"integer"},"Type":{"type":"object","properties":{"Protocol":{"type":"string"}}},
          "":{"type":"integer"},"1st":{"type":"integer"},"a-b":{"type":"integer"},"a_b":{"type":"integer"},"a b":{"type":"integer"},
          "\") }; fatalError(\"":{"type":"integer"},"\\(1)":{"type":"integer"},"line\nbreak":{"type":"integer"},"\ud83c\udf89":{"type":"integer"},"\u540d\u524d":{"type":"string"},"cafe\u0301":{"type":"string"},
          "string":{"type":"object","properties":{"date":{"type":"object","properties":{"x":{"type":"integer"}}}}},
          "codingKeys":{"type":"array","items":{"type":"object","properties":{"HTTPServerURL":{"type":"string"},"userID":{"type":"string"}}}},
          "choice":{"enum":["","none","some","self","a\nb","A","a","\"","default","Stra\u00dfe"]},
          "hostileNames":{"type":"object","properties":{"hostileNames":{"type":"boolean"}}}}}
        """#),
    GoldenCase(name: "TreeNode", schema: #"""
        {"type":"object","required":["name"],"properties":{
          "name":{"type":"string"},"children":{"type":"array","items":{"$ref":"#"}},"parent":{"$ref":"#"},
          "links":{"type":"object","additionalProperties":{"$ref":"#/$defs/link"}},"main":{"$ref":"#/$defs/link"}},
         "$defs":{"link":{"type":"object","required":["to"],"properties":{"to":{"$ref":"#"},"weight":{"$ref":"#/$defs/weight"}}},"weight":{"type":"integer"}}}
        """#),
    GoldenCase(name: "Loose", schema: #"""
        {"type":"object","required":["id","any","nothing","mixed"],"additionalProperties":{"type":"string"},"properties":{
          "id":{"type":["string","integer"]},"any":true,"nothing":{"type":"null"},"mixed":{"enum":[1,"a"]},
          "choice":{"oneOf":[{"type":"string"},{"type":"boolean"}]},"both":{"allOf":[{"type":"object"},{"required":["a"]}]},
          "exact":{"type":"number"},"large":{"type":"integer","maximum":18446744073709551615},"list":{"type":"array"},"pair":{"type":"array","prefixItems":[{"type":"integer"},{"type":"string"}]},
          "free":{"type":"object"},"anchor":{"$ref":"#there"},"there":{"$anchor":"there","type":"string"}}}
        """#, numbers: .jsonNumber),
    GoldenCase(name: "Matrix", schema: #"{"type":["array","null"],"description":"Rows of points.","items":{"type":"array","items":{"type":"object","required":["x"],"properties":{"x":{"type":"number"}}}}}"#),
]

@Test(arguments: goldenCases) func generatedSourceMatchesTheCommittedFile(_ example: GoldenCase) throws {
    let source = try example.source()
    // To accept new output: SWIFT_JSON_WRITE_GOLDEN=1 swift test --filter JSONCodeGenTests, then review the diff.
    if ProcessInfo.processInfo.environment["SWIFT_JSON_WRITE_GOLDEN"] == "1" { try Data(source.utf8).write(to: example.file) }
    let committed = try String(decoding: Data(contentsOf: example.file), as: UTF8.self)
    #expect(source == committed, "Golden/\(example.name).swift is out of date")
}
