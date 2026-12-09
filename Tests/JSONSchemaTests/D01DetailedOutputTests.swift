// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSON
import JSONSchema
import Testing

private func d01OutputPlan(_ schema: String) throws -> CompiledJSONSchema {
    try JSONSchemaCompiler().compileWithReport(JSONParser().parse(schema)).result
}
private func d01Output(_ schema: String,_ instance: String = "null",
                       options: JSONSchemaOptions = .init()) throws -> JSONDetailedValidationResult {
    let plan = try d01OutputPlan(schema)
    return try JSONSchemaValidator(options: options).validateDetailed(JSONParser().parse(instance),against: plan)
}
private func d01OutputRefuses(_ metric: JSONResourceMetric,_ body: () throws -> Void) throws {
    do { try body(); Issue.record("expected resource refusal: \(metric)") }
    catch let failure as JSONFailure { #expect(failure.resource?.metric == metric) }
}

@Test func d01DetailedOutputPreservesRootAndCondensesOnlyCompleteStructuralWrappers() throws {
    let fixtures: [(String,String)] = [
        ("true",#"{"valid":true,"keywordLocation":"","instanceLocation":"","absoluteKeywordLocation":"urn:swift-json:root#","diagnosticsComplete":true,"annotations":[]}"#),
        ("false",#"{"valid":false,"keywordLocation":"","instanceLocation":"","absoluteKeywordLocation":"urn:swift-json:root#","diagnosticsComplete":true,"error":"false schema"}"#),
        (#"{"allOf":[{"type":"number"}]}"#,#"{"valid":false,"keywordLocation":"","instanceLocation":"","absoluteKeywordLocation":"urn:swift-json:root#","diagnosticsComplete":true,"errors":[{"valid":false,"keywordLocation":"/allOf/0/type","instanceLocation":"","absoluteKeywordLocation":"urn:swift-json:root#/allOf/0/type","error":"type"}]}"#),
        (#"{"allOf":[false,false]}"#,#"{"valid":false,"keywordLocation":"","instanceLocation":"","absoluteKeywordLocation":"urn:swift-json:root#","diagnosticsComplete":true,"errors":[{"valid":false,"keywordLocation":"/allOf","instanceLocation":"","absoluteKeywordLocation":"urn:swift-json:root#/allOf","errors":[{"valid":false,"keywordLocation":"/allOf/0","instanceLocation":"","absoluteKeywordLocation":"urn:swift-json:root#/allOf/0","error":"false schema"},{"valid":false,"keywordLocation":"/allOf/1","instanceLocation":"","absoluteKeywordLocation":"urn:swift-json:root#/allOf/1","error":"false schema"}]}]}"#)
    ]
    for (schema,expectedText) in fixtures {
        let result = try d01Output(schema)
        let output = try result.output()
        let expected = try JSONParser().parse(expectedText)
        #expect(output == expected)
        #expect(try JSONWriter().write(output) == JSONWriter().write(expected))
    }
    var limits = JSONLimits.balanced
    limits[.issues] = 1
    let partial = try d01Output(#"{"allOf":[false,false]}"#,options: .init(limits: limits,diagnosticPolicy: .bestEffort))
    let expected = try JSONParser().parse(#"{"valid":false,"keywordLocation":"","instanceLocation":"","absoluteKeywordLocation":"urn:swift-json:root#","diagnosticsComplete":false,"errors":[{"valid":false,"keywordLocation":"/allOf","instanceLocation":"","absoluteKeywordLocation":"urn:swift-json:root#/allOf","errors":[{"valid":false,"keywordLocation":"/allOf/0","instanceLocation":"","absoluteKeywordLocation":"urn:swift-json:root#/allOf/0","error":"false schema"}]}]}"#)
    #expect(!partial.isValid && !partial.diagnosticsComplete)
    #expect(try partial.output() == expected)
    limits[.issues] = 0
    let empty = try d01Output(#"{"allOf":[false,false]}"#,options: .init(limits: limits,diagnosticPolicy: .bestEffort))
    #expect(try empty.output().objectValue?["errors"] == .array([]))
}

@Test func d01DetailedOutputRetainsLocalPayloadAlongsideChildrenAndActualTargets() throws {
    let contains = try d01Output(#"{"contains":{"type":"number"},"minContains":2}"#,"[null,null]")
    let expected = try JSONParser().parse(#"{"valid":false,"keywordLocation":"","instanceLocation":"","absoluteKeywordLocation":"urn:swift-json:root#","diagnosticsComplete":true,"errors":[{"valid":false,"keywordLocation":"/contains","instanceLocation":"","absoluteKeywordLocation":"urn:swift-json:root#/contains","error":"contains","errors":[{"valid":false,"keywordLocation":"/contains/type","instanceLocation":"/0","absoluteKeywordLocation":"urn:swift-json:root#/contains/type","error":"type"},{"valid":false,"keywordLocation":"/contains/type","instanceLocation":"/1","absoluteKeywordLocation":"urn:swift-json:root#/contains/type","error":"type"}]}]}"#)
    #expect(try contains.output() == expected)
    let reference = try d01Output(##"{"$id":"https://e.test/root","$defs":{"target":{"type":"number"}},"properties":{"a/b":{"$ref":"#/$defs/target"}}}"##,#"{"a/b":null}"#)
    let target = try JSONParser().parse(#"{"valid":false,"keywordLocation":"","instanceLocation":"","absoluteKeywordLocation":"https://e.test/root#","diagnosticsComplete":true,"errors":[{"valid":false,"keywordLocation":"/properties/a~1b/$ref/type","instanceLocation":"/a~1b","absoluteKeywordLocation":"https://e.test/root#/$defs/target/type","error":"type"}]}"#)
    #expect(try reference.output() == target)
}

@Test func d01DetailedOutputExactAnnotationPayloadAndOfficialMinimumShape() throws {
    let annotation = try d01Output(#"{"properties":{"a":{"title":"alpha"}},"default":null}"#,#"{"a":0}"#,options: .init(output: .flag,collectAnnotations: true))
    let expected = try JSONParser().parse(#"{"valid":true,"keywordLocation":"","instanceLocation":"","absoluteKeywordLocation":"urn:swift-json:root#","diagnosticsComplete":true,"annotations":[{"valid":true,"keywordLocation":"/properties","instanceLocation":"","absoluteKeywordLocation":"urn:swift-json:root#/properties","annotation":["a"],"annotations":[{"valid":true,"keywordLocation":"/properties/a/title","instanceLocation":"/a","absoluteKeywordLocation":"urn:swift-json:root#/properties/a/title","annotation":"alpha"}]},{"valid":true,"keywordLocation":"/default","instanceLocation":"","absoluteKeywordLocation":"urn:swift-json:root#/default","annotation":null}]}"#)
    let output = try annotation.output()
    #expect(output == expected)
    let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/Schema/OutputSchema-2020-12.json")
    let document = try JSONSchemaDocument(JSONParser().parse(Data(contentsOf: fixture)),retrievalURI: JSONSchemaURI("https://json-schema.org/draft/2020-12/output/schema"))
    let registry = try JSONSchemaRegistry(documents: [document])
    let entry = try JSONParser().parse(##"{"$ref":"https://json-schema.org/draft/2020-12/output/schema#/$defs/detailed"}"##)
    let shape = try JSONSchemaCompiler().compile(JSONSchemaDocument(entry),registry: registry)
    let validator = JSONSchemaValidator(options: .init(formatAssertion: true))
    #expect(try validator.validate(output,against: shape).isValid)
    let invalid = try d01Output(#"{"allOf":[false,false]}"#)
    #expect(try validator.validate(invalid.output(),against: shape).isValid)
    #expect(try validator.validate(d01Output("false").output(),against: shape).isValid)
}

@Test func d01DetailedOutputIndependentResourceBoundariesAndRepeatedMaterialization() throws {
    let plan = try d01OutputPlan(#"{"allOf":[false,false]}"#)
    let validator = JSONSchemaValidator(options: .init(output: .flag,diagnosticPolicy: .bestEffort))
    let captured = try validator.validateDetailedWithReport(.null,against: plan)
    #expect(captured.statistics[.nodes] == 1)
    let output = try captured.result.outputWithReport()
    let bytes = try JSONWriter().write(output.result)
    #expect(output.statistics[.outputBytes] == UInt64(bytes.count))
    let repeated = try captured.result.outputWithReport()
    #expect(repeated.result == output.result && repeated.statistics == output.statistics)
    var exact = JSONLimits.balanced
    exact[.outputBytes] = UInt64(bytes.count)
    #expect(try captured.result.output(limits: exact) == output.result)
    exact[.outputBytes] -= 1
    try d01OutputRefuses(.outputBytes) { _ = try captured.result.output(limits: exact) }
    for (metric,limit) in [(JSONResourceMetric.maxDepth,UInt64(4)),(.arrayItems,1),(.issues,1),(.workUnits,0),(.retainedBytes,0)] {
        var bounded = JSONLimits.balanced; bounded[metric] = limit
        try d01OutputRefuses(metric) { _ = try captured.result.output(limits: bounded) }
    }
    let valid = try d01Output(#"{"default":{"payload":[1,2]}}"#,options: .init(collectAnnotations: true))
    var bounded = JSONLimits.balanced; bounded[.annotationBytes] = 0
    try d01OutputRefuses(.annotationBytes) { _ = try valid.output(limits: bounded) }
    #expect(try valid.output().objectValue?["valid"] == .boolean(true))
}
