// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONSchema
import Testing

// Members and items whose schema only asserts are decided without an evaluation frame.
// These cases fix what must not depend on that: issues, their order and locations, and limits.

private func compiled(_ schema: String) throws -> CompiledJSONSchema {
    try JSONSchemaCompiler().compile(JSONSchemaDocument(JSONParser().parse(schema)))
}
private func issues(_ result: JSONValidationResult) -> [String] {
    result.issues.map { "\($0.instanceLocation.string) \($0.keywordLocation.string)" }
}

@Test func leafIssuesKeepEveryFailureInOrder() throws {
    let plan = try compiled(#"""
    {"properties":{"id":{"format":"date","pattern":"^[a-z]+$","maxLength":2,"type":"string","enum":["x"]},
                   "list":{"items":{"type":"integer","minimum":2}}},
     "additionalProperties":{"type":"boolean"}}
    """#)
    let instance = try JSONParser().parse(#"{"extra":1,"list":[3,"a",1],"id":"A-1","ok":true}"#)
    let result = try plan.validate(instance, options: .init(formatAssertion: true))
    #expect(!result.isValid && result.diagnosticsComplete)
    #expect(issues(result) == [
        "/list/1 /properties/list/items/type", "/list/2 /properties/list/items/minimum",
        "/id /properties/id/maxLength", "/id /properties/id/enum", "/id /properties/id/pattern", "/id /properties/id/format",
        "/extra /additionalProperties/type",
    ])
}

@Test(arguments: [31, 32, 63, 64, 65, 200]) func wideObjectsSeparateDeclaredAndAdditionalMembers(count: Int) throws {
    // Every third name is undeclared; the instance lists its members in reverse.
    let names = (0..<count).map { "k\($0)" }
    let declared = names.enumerated().filter { $0.offset % 3 != 0 }.map { #""\#($0.element)":{"type":"integer"}"# }
    let plan = try compiled(#"{"properties":{\#(declared.joined(separator: ","))},"patternProperties":{"9$":true},"additionalProperties":false}"#)
    let instance = try JSONParser().parse("{" + names.reversed().map { #""\#($0)":1"# }.joined(separator: ",") + "}")
    let result = try plan.validate(instance)
    let expected = names.enumerated().filter { $0.offset % 3 == 0 && !$0.element.hasSuffix("9") }.map { "/\($0.element) /additionalProperties" }
    #expect(issues(result) == expected.reversed())
}

@Test func unevaluatedLocationsSeeLeavesDecidedInPlace() throws {
    let plan = try compiled(#"""
    {"allOf":[{"properties":{"a":{"type":"integer"}}},{"$ref":"#/$defs/b"}],"unevaluatedProperties":false,
     "$defs":{"b":{"patternProperties":{"^b":{"type":"string"}}}}}
    """#)
    #expect(try plan.validate(JSONParser().parse(#"{"a":1,"b1":"x"}"#)).isValid)
    let refused = try plan.validate(JSONParser().parse(#"{"a":1,"c":1,"b1":"x"}"#))
    #expect(issues(refused) == ["/c /unevaluatedProperties"])
    let items = try compiled(#"{"prefixItems":[{"type":"integer"}],"contains":{"type":"string"},"unevaluatedItems":{"type":"null"}}"#)
    #expect(try items.validate(JSONParser().parse(#"[1,"a",null]"#)).isValid)
    #expect(issues(try items.validate(JSONParser().parse(#"[1,"a",2]"#))) == ["/2 /unevaluatedItems/type"])
}

@Test func leavesObeyTheFrameLimit() throws {
    let plan = try compiled(#"{"properties":{"a":{"properties":{"b":{"type":"integer"}}}}}"#)
    let instance = try JSONParser().parse(#"{"a":{"b":1}}"#)
    var limits = JSONLimits.balanced
    limits[.evaluationFrames] = 3
    #expect(try plan.validate(instance, options: .init(limits: limits)).isValid)
    limits[.evaluationFrames] = 2
    do { _ = try plan.validate(instance, options: .init(limits: limits)); Issue.record("expected a refusal") }
    catch let failure as JSONFailure { #expect(failure.resource?.metric == .evaluationFrames) }
}

@Test func lengthsCountUnicodeScalars() throws {
    let plan = try compiled(#"{"minLength":300,"maxLength":300}"#)
    for scalar in ["a", "ü", "語", "😀"] {
        #expect(try plan.validate(.string(String(repeating: scalar, count: 300))).isValid)
        #expect(try !plan.validate(.string(String(repeating: scalar, count: 299))).isValid)
        #expect(try !plan.validate(.string(String(repeating: scalar, count: 301))).isValid)
    }
}
