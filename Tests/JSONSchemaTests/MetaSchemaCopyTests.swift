// SPDX-License-Identifier: Apache-2.0
import Testing
import JSON
import JSONSchema

// A caller schema that is an identical copy of a built-in meta-schema stands in for it, as in
// Bowtie's "Draft2020-12_MetaSchema" benchmark. A different document under the same identifier
// still fails.

private func official() throws -> JSON {
    guard let document = try JSONSchemaRegistry.draft2020_12().documents.first(where: {
        $0.retrievalURI?.string == "https://json-schema.org/draft/2020-12/schema"
    }) else { throw JSONSchemaCompilationFailure(.metaSchema) }
    return document.raw
}

@Test func identicalCopyOfTheOfficialMetaSchemaCompilesAndValidatesItself() throws {
    let copy = try official()
    let compiled = try JSONSchemaCompiler().compile(JSONSchemaDocument(copy))
    let validator = JSONSchemaValidator()
    #expect(try validator.validate(copy, against: compiled).isValid)
    #expect(try validator.validate(JSONParser().parse(#"{"type":"object","minimum":1}"#), against: compiled).isValid)
    #expect(try !validator.validate(JSONParser().parse(#"{"type":12}"#), against: compiled).isValid)
    #expect(try !validator.validate(JSONParser().parse(#"{"properties":{"a":{"minimum":"x"}}}"#), against: compiled).isValid)
}

@Test func differentDocumentUnderTheOfficialIdentifierStillFails() throws {
    let impostor = try JSONParser().parse(#"{"$id":"https://json-schema.org/draft/2020-12/schema","type":"string"}"#)
    #expect(throws: JSONSchemaCompilationFailure.self) { try JSONSchemaCompiler().compile(JSONSchemaDocument(impostor)) }
}

@Test func identicalCopyOfAVocabularyMetaSchemaStandsIn() throws {
    guard let core = try JSONSchemaRegistry.draft2020_12().documents.first(where: {
        $0.retrievalURI?.string == "https://json-schema.org/draft/2020-12/meta/core"
    }) else { Issue.record("no core"); return }
    let compiled = try JSONSchemaCompiler().compile(JSONSchemaDocument(core.raw))
    #expect(try JSONSchemaValidator().validate(JSONParser().parse(#"{"$id":"https://example.com/x"}"#), against: compiled).isValid)
    #expect(try !JSONSchemaValidator().validate(JSONParser().parse(#"{"$id":12}"#), against: compiled).isValid)
}
