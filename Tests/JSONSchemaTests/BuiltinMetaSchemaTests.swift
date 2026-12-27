// SPDX-License-Identifier: Apache-2.0
import Testing
import JSON
import JSONSchema

// The compiler no longer evaluates the packaged meta-schemas on every compile: they are pinned
// by size and SHA-256 when loaded, so their validity is checked here once instead.

@Test func builtinMetaSchemasAreValidAgainstTheOfficialMetaSchema() throws {
    let official = try JSONSchemaCompiler().compile(JSONSchemaDocument(JSONParser().parse(#"{"$ref":"https://json-schema.org/draft/2020-12/schema"}"#)))
    let builtins = try JSONSchemaRegistry.draft2020_12().documents
    #expect(builtins.count == 9)
    for document in builtins {
        let result = try JSONSchemaValidator(options: .init(output: .flag)).validate(document.raw, against: official)
        #expect(result.isValid, "\(document.retrievalURI?.string ?? "?")")
    }
    for formatAssertion in [false, true] {
        let asserting = try JSONSchemaCompiler(options: .init(formatAssertion: formatAssertion)).compile(JSONSchemaDocument(JSONParser().parse(#"{"$ref":"https://json-schema.org/draft/2020-12/schema"}"#)))
        for document in builtins { #expect(try JSONSchemaValidator(options: .init(formatAssertion: formatAssertion)).validate(document.raw, against: asserting).isValid) }
    }
}

@Test func callerSchemasAreStillCheckedAgainstTheMetaSchema() {
    #expect(throws: JSONSchemaCompilationFailure.self) {
        try JSONSchemaCompiler().compile(JSONSchemaDocument(JSONParser().parse(#"{"type":12}"#)))
    }
    #expect(throws: JSONSchemaCompilationFailure.self) {
        try JSONSchemaCompiler().compile(JSONSchemaDocument(JSONParser().parse(#"{"properties":{"a":{"minimum":"x"}}}"#)))
    }
}
