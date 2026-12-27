// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import JSON
@testable import JSONSchema

// The meta-schemas are compiled into the library (ADR 0025). The compiler neither re-reads,
// re-hashes nor re-validates them per compile, so these tests hold the pins instead.

@Test func embeddedMetaSchemasMatchTheVendoredFilesAndPins() throws {
    let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Sources/JSONSchema/Resources/Draft2020-12")
    let provenance = try JSONParser().parse(Data(contentsOf: source.appendingPathComponent("Provenance.json")))
    guard case .array(let files)? = provenance["files"] else { Issue.record("Provenance.json has no files"); return }
    let embedded = JSONSchemaRegistry.builtinMetaSchemas
    #expect(embedded.count == files.count && embedded.count == 9)
    for (entry, file) in zip(embedded, files) {
        guard case .string(let path)? = file["path"], case .string(let identifier)? = file["id"],
              case .string(let sha256)? = file["sha256"] else { Issue.record("Malformed provenance entry"); continue }
        let vendored = try [UInt8](Data(contentsOf: source.appendingPathComponent(path)))
        #expect(entry.identifier == identifier)
        #expect(entry.sha256 == sha256)
        #expect(Array(entry.text.utf8) == vendored, "\(path) differs from the embedded copy")
        #expect(entry.bytes == UInt64(vendored.count))
        var meter = try JSONWorkMeter(limits: .balanced, domain: .schemaCompilation)
        #expect(try JSONSHA256Core.hexadecimal(entry.text.utf8, accounting: &meter) == sha256)
    }
}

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
