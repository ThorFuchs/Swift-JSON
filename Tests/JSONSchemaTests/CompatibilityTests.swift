// SPDX-License-Identifier: Apache-2.0
import Testing
import JSON
import JSONSchema

// Opt-in behavior from drafts before 2020-12 (`JSONSchemaOptions.compatibility`).

private func compile(_ schema: String, _ compatibility: JSONSchemaCompatibility = [], remotes: [(String, String)] = []) throws -> CompiledJSONSchema {
    var options = JSONSchemaOptions(); options.compatibility = compatibility
    let documents = try remotes.map { try JSONSchemaDocument(JSONParser().parse($0.1), retrievalURI: JSONSchemaURI($0.0)) }
    return try JSONSchemaCompiler(options: options).compile(JSONSchemaDocument(JSONParser().parse(schema)), registry: JSONSchemaRegistry(documents: documents))
}
private func valid(_ instance: String, _ plan: CompiledJSONSchema, collectAnnotations: Bool = false) throws -> Bool {
    try JSONSchemaValidator(options: .init(collectAnnotations: collectAnnotations)).validate(JSONParser().parse(instance), against: plan).isValid
}
private func refused(_ schema: String, _ compatibility: JSONSchemaCompatibility, remotes: [(String, String)] = []) -> Bool {
    do { _ = try compile(schema, compatibility, remotes: remotes); return false }
    catch let failure as JSONSchemaCompilationFailure { return failure.category == .dialect }
    catch { return false }
}

@Test func compatibilityIsEmptyByDefault() throws {
    #expect(JSONSchemaOptions().compatibility.isEmpty)
    let plan = try compile(#"{"dependencies":{"bar":["foo"],"baz":false}}"#)
    #expect(try valid(#"{"bar":1,"baz":2}"#, plan))
    #expect(refused(#"{"$schema":"http://json-schema.org/draft-07/schema#"}"#, []))
    #expect(refused(#"{"$schema":"https://json-schema.org/draft/2019-09/schema"}"#, [.legacyDependencies]))
}

@Test func legacyDependenciesAssertArraysAndApplySchemas() throws {
    let plan = try compile(#"{"dependencies":{"bar":["foo"],"quux":{"required":["corge"]},"never":false,"always":true}}"#, .legacyDependencies)
    #expect(try valid(#"{}"#, plan))
    #expect(try valid(#"{"foo":1,"bar":2}"#, plan))
    #expect(try !valid(#"{"bar":2}"#, plan))
    #expect(try !valid(#"{"quux":1}"#, plan))
    #expect(try valid(#"{"quux":1,"corge":2}"#, plan))
    #expect(try !valid(#"{"never":1}"#, plan))
    #expect(try valid(#"{"always":1}"#, plan))
    #expect(try valid(#"["bar"]"#, plan))
    #expect(try valid(#"12"#, plan))
}

@Test func legacyDependenciesReportTheirKeywordLocation() throws {
    let plan = try compile(#"{"dependencies":{"bar":["foo"],"quux":{"required":["corge"]}}}"#, .legacyDependencies)
    let missing = try JSONSchemaValidator().validate(JSONParser().parse(#"{"bar":1}"#), against: plan)
    #expect(missing.issues.contains { $0.keywordLocation.description.contains("dependencies") })
    let schema = try JSONSchemaValidator().validate(JSONParser().parse(#"{"quux":1}"#), against: plan)
    #expect(schema.issues.contains { $0.keywordLocation.description.contains("dependencies/quux") })
}

@Test func legacyDependenciesWorkUnderUnevaluatedProperties() throws {
    let plan = try compile(#"{"dependencies":{"a":{"properties":{"b":true}}},"unevaluatedProperties":false}"#, .legacyDependencies)
    #expect(try !valid(#"{"a":1,"b":2}"#, plan), "b is evaluated through dependencies, a by nothing")
    let declared = try compile(#"{"properties":{"a":true},"dependencies":{"a":{"properties":{"b":true}}},"unevaluatedProperties":false}"#, .legacyDependencies)
    #expect(try valid(#"{"a":1,"b":2}"#, declared))
    #expect(try !valid(#"{"a":1,"c":2}"#, declared))
}

@Test func historicDraft7IgnoresKeywordsItDoesNotDefine() throws {
    let remote = ("http://localhost:1234/draft7/ignore-dependentRequired.json",
                  #"{"$schema":"http://json-schema.org/draft-07/schema#","dependentRequired":{"foo":["bar"]},"prefixItems":[{"type":"string"}],"minContains":5,"unevaluatedProperties":false}"#)
    let plan = try compile(#"{"allOf":[{"properties":{"foo":true}},{"$ref":"http://localhost:1234/draft7/ignore-dependentRequired.json"}]}"#, .historicDialects, remotes: [remote])
    #expect(try valid(#"{"foo":"any value"}"#, plan))
    #expect(try valid(#"{"zip":1}"#, plan))
    #expect(refused(#"{"$ref":"http://localhost:1234/draft7/ignore-dependentRequired.json"}"#, [], remotes: [remote]))
}

@Test func historicDraft7AppliesTheKeywordsItShares() throws {
    let plan = try compile(#"{"$schema":"http://json-schema.org/draft-07/schema#","type":"object","properties":{"n":{"type":"integer","minimum":2}},"dependencies":{"a":["b"]},"contains":{"const":1}}"#, .historicDialects)
    #expect(try valid(#"{"n":3}"#, plan))
    #expect(try !valid(#"{"n":1}"#, plan))
    #expect(try !valid(#"{"a":1}"#, plan), "Draft 7 defines dependencies, so it applies without legacyDependencies")
    #expect(try !valid(#"[]"#, plan))
}

@Test func historicDraft7IgnoresTheSiblingsOfRef() throws {
    let plan = try compile(##"{"$schema":"http://json-schema.org/draft-07/schema#","definitions":{"n":{"type":"integer"}},"properties":{"x":{"$ref":"#/definitions/n","maximum":0,"format":"email","title":"X"}}}"##, .historicDialects)
    #expect(try valid(#"{"x":5}"#, plan))
    #expect(try valid(#"{"x":5}"#, plan, collectAnnotations: true))
    #expect(try !valid(#"{"x":"five"}"#, plan))
    #expect(refused(##"{"$schema":"http://json-schema.org/draft-07/schema#","properties":{"x":{"$id":"https://e.test/x","$ref":"#"}}}"##, .historicDialects))
}

@Test func historicDraft2019KeepsItsOwnKeywords() throws {
    let remote = ("http://localhost:1234/draft2019-09/ignore-prefixItems.json",
                  #"{"$id":"http://localhost:1234/draft2019-09/ignore-prefixItems.json","$schema":"https://json-schema.org/draft/2019-09/schema","prefixItems":[{"type":"string"}]}"#)
    let plan = try compile(#"{"type":"array","$ref":"http://localhost:1234/draft2019-09/ignore-prefixItems.json"}"#, .historicDialects, remotes: [remote])
    #expect(try valid(#"[1]"#, plan))
    let own = try compile(#"{"$schema":"https://json-schema.org/draft/2019-09/schema","dependentRequired":{"foo":["bar"]},"contains":{"const":1},"maxContains":1,"unevaluatedProperties":false,"properties":{"foo":true,"bar":true}}"#, .historicDialects)
    #expect(try !valid(#"{"foo":1}"#, own))
    #expect(try valid(#"{"foo":1,"bar":2}"#, own))
    #expect(try !valid(#"{"foo":1,"bar":2,"baz":3}"#, own))
    #expect(try !valid(#"[1,1]"#, own))
}

@Test func historicDialectsRefuseWhatTheyWouldMisread() {
    #expect(refused(#"{"$schema":"http://json-schema.org/draft-07/schema#","items":[{"type":"string"}]}"#, .historicDialects))
    #expect(refused(#"{"$schema":"https://json-schema.org/draft/2019-09/schema","properties":{"a":{"items":[true]}}}"#, .historicDialects))
    #expect(refused(#"{"$schema":"https://json-schema.org/draft/2019-09/schema","$recursiveAnchor":true}"#, .historicDialects))
    #expect(refused(##"{"$schema":"https://json-schema.org/draft/2019-09/schema","additionalProperties":{"$recursiveRef":"#"}}"##, .historicDialects))
    // A nested "$schema" may only repeat the dialect in effect.
    #expect(refused(#"{"$schema":"http://json-schema.org/draft-07/schema#","properties":{"a":{"$schema":"https://json-schema.org/draft/2020-12/schema"}}}"#, .historicDialects))
    #expect(refused(#"{"properties":{"a":{"$schema":"http://json-schema.org/draft-07/schema#"}}}"#, .historicDialects))
    // Only the official identifiers, without a non-empty fragment.
    #expect(refused(#"{"$schema":"http://json-schema.org/draft-07/schema#/definitions"}"#, .historicDialects))
    #expect(refused(#"{"$schema":"https://json-schema.org/draft/2019-09/schema/"}"#, .historicDialects))
    #expect(refused(#"{"$schema":"http://json-schema.org/draft-04/schema#"}"#, .historicDialects))
}

@Test func historicDialectsDoNotChangeDraft202012() throws {
    let plan = try compile(#"{"prefixItems":[{"type":"string"}],"dependentRequired":{"a":["b"]}}"#, [.historicDialects])
    #expect(try !valid(#"[1]"#, plan))
    #expect(try !valid(#"{"a":1}"#, plan))
    let nested = try compile(#"{"$schema":"http://json-schema.org/draft-07/schema#","properties":{"a":{"$schema":"http://json-schema.org/draft-07/schema","type":"string"}}}"#, .historicDialects)
    #expect(try !valid(#"{"a":1}"#, nested), "a nested $schema that repeats the dialect is accepted")
}

@Test func historicResourcesStillMeetTheDraft202012MetaSchema() {
    #expect(throws: JSONSchemaCompilationFailure.self) {
        try compile(#"{"$schema":"http://json-schema.org/draft-07/schema#","minimum":"one"}"#, .historicDialects)
    }
}

@Test func historicDialectsAreRecognizedWithoutTheirMetaSchemas() throws {
    // The Draft 7 and 2019-09 meta-schemas are recognized by identifier; nothing is retrieved or bundled.
    for dialect in ["http://json-schema.org/draft-07/schema#", "http://json-schema.org/draft-07/schema", "https://json-schema.org/draft/2019-09/schema"] {
        #expect(try valid("1", compile("{\"$schema\":\"\(dialect)\",\"type\":\"integer\"}", .historicDialects)))
    }
}
