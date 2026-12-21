// SPDX-License-Identifier: Apache-2.0
import Testing
import JSON
import JSONSchema

// Regressions from the official JSON-Schema-Test-Suite annotation tests, found through Bowtie.

private func annotations(_ schema: String, _ instance: String) throws -> [JSONEvaluationAnnotation] {
    let plan = try JSONSchemaCompiler().compile(JSONSchemaDocument(JSONParser().parse(schema)))
    let result = try JSONSchemaValidator(options: .init(collectAnnotations: true)).validate(JSONParser().parse(instance), against: plan)
    #expect(result.isValid)
    return result.annotations
}

private func detailedOutput(_ schema: String, _ instance: String) throws -> String {
    let plan = try JSONSchemaCompiler().compile(JSONSchemaDocument(JSONParser().parse(schema)))
    let result = try plan.validateDetailed(JSONParser().parse(instance), options: .init(collectAnnotations: true))
    #expect(result.isValid)
    return try JSONWriter().writeString(result.output())
}

@Test func contentSchemaIsIgnoredWithoutContentMediaType() throws {
    let without = try annotations(#"{"contentSchema":{"type":"number"}}"#, #""42""#)
    #expect(!without.contains { $0.keyword == JSONKey("contentSchema") })
    let with = try annotations(#"{"contentMediaType":"application/json","contentSchema":{"type":"number"}}"#, #""42""#)
    #expect(with.contains { $0.keyword == JSONKey("contentSchema") })
    #expect(with.contains { $0.keyword == JSONKey("contentMediaType") })
}

@Test func propertyNamesDoesNotAnnotatePropertyValues() throws {
    let schema = #"{"propertyNames":{"const":"foo","title":"Foo"}}"#
    let found = try annotations(schema, #"{"foo":42}"#)
    #expect(!found.contains { $0.keyword == JSONKey("title") })
    #expect(try !detailedOutput(schema, #"{"foo":42}"#).contains(#""Foo""#))
}

@Test func propertyNamesStillReportsErrors() throws {
    let plan = try JSONSchemaCompiler().compile(JSONSchemaDocument(JSONParser().parse(#"{"propertyNames":{"const":"foo","title":"Foo"}}"#)))
    let result = try JSONSchemaValidator().validate(JSONParser().parse(#"{"bar":1}"#), against: plan)
    #expect(!result.isValid)
    #expect(!result.issues.isEmpty)
}
