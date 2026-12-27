import Foundation
import JSON
import JSONSchema
import Testing

private struct Vectors: Decodable {
    struct Case: Decodable { let base, reference, expected: String }
    let cases: [Case]
}

@Test func referencesResolveAsInRFC3986() throws {
    let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures/Schema/URIResolution.json")
    let cases = try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: file)).cases
    #expect(cases.count == 54)
    for item in cases {
        let resolved = try JSONSchemaURI(item.reference, relativeTo: JSONSchemaURI(item.base))
        // The expected values of the RFC are compared in normalized spelling.
        #expect(try resolved.string == JSONSchemaURI(item.expected).string, "\(item.base) + \(item.reference)")
    }
}

@Test(arguments: [
    ("tag:e.test,2026:a/b", "..//c", "tag:/.//c"),
    ("a:/b", "/.//c", "a:/.//c"),
    ("a:/.//c", "#x", "a:/.//c#x"),
    ("a:/.//c", "d", "a:/.//d"),
    ("https://e.test/a", ".//c", "https://e.test//c")
]) func aPathNeverTurnsIntoAnAuthority(base: String, reference: String, expected: String) throws {
    let resolved = try JSONSchemaURI(reference, relativeTo: JSONSchemaURI(base))
    #expect(resolved.string == expected)
    #expect(try JSONSchemaURI(resolved.string) == resolved)
}

@Test(arguments: ["https://e.test/tree", "urn:example:tree"])
func anEmptyReferenceNamesTheWholeResource(id: String) throws {
    let text = #"{"$id":"\#(id)","type":"object","additionalProperties":{"$ref":""}}"#
    let schema = try JSONSchemaCompiler().compile(JSONSchemaDocument(JSONParser().parse(text)))
    let validator = JSONSchemaValidator()
    #expect(try validator.validate(JSONParser().parse(#"{"a":{"b":{}}}"#), against: schema).isValid)
    #expect(try !validator.validate(JSONParser().parse(#"{"a":{"b":1}}"#), against: schema).isValid)
}
