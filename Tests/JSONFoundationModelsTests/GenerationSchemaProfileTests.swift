// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONFoundationModels
import JSONSchema
import JSONSchemaDSL
import Testing

private func schema(_ text: String) throws -> JSON { try JSONParser().parse(text) }

private func rejection(_ text: String, limits: JSONLimits = .balanced) throws -> JSONGenerationFailure? {
    do { try JSONGenerationSchemaProfile.check(schema(text), limits: limits); return nil }
    catch let failure as JSONGenerationFailure { return failure }
}

private func pointer(_ failure: JSONGenerationFailure?) -> String? {
    failure.map { $0.description }
}

private let recipe = #"""
{"type": "object", "title": "Recipe", "description": "A dish",
 "properties": {
   "name": {"type": "string", "description": "Display name"},
   "minutes": {"type": "integer", "minimum": 1, "maximum": 600},
   "rating": {"type": "number", "minimum": 0, "maximum": 5},
   "vegan": {"type": "boolean"},
   "course": {"type": "string", "enum": ["starter", "main", "dessert"]},
   "steps": {"type": "array", "minItems": 1, "maxItems": 20, "items": {"type": "string"}},
   "author": {"type": "object", "properties": {"name": {"type": "string"}}, "required": ["name"],
              "additionalProperties": false}
 },
 "required": ["name", "steps"], "additionalProperties": false,
 "x-order": ["name", "minutes", "rating", "vegan", "course", "steps", "author"]}
"""#

@Test func generationProfileAdmitsEverySupportedDeclaration() throws {
    let value = try schema(recipe)
    try JSONGenerationSchemaProfile.check(value)
    // The profile is a subset of Draft 2020-12.
    _ = try JSONSchemaCompiler().compile(JSONSchemaDocument(value))
}

@Test func generationProfileNamesTheFirstUnsupportedDeclaration() throws {
    #expect(pointer(try rejection(#"{"type": "object", "properties": {"code": {"type": "string", "pattern": "^a"}}, "required": [], "additionalProperties": false}"#))
            == "unsupportedSchema at /properties/code/pattern")
    #expect(pointer(try rejection(#"{"type": "object", "properties": {"a": {"oneOf": [{"type": "string"}]}}, "required": [], "additionalProperties": false}"#))
            == "unsupportedSchema at /properties/a")
    #expect(pointer(try rejection(#"{"type": "object", "properties": {"a": {"type": "array", "items": {"type": "null"}}}, "required": [], "additionalProperties": false}"#))
            == "unsupportedSchema at /properties/a/items")
    #expect(pointer(try rejection(#"{"type": "object", "properties": {"n": {"type": "integer", "enum": ["a"]}}, "required": [], "additionalProperties": false}"#))
            == "unsupportedSchema at /properties/n/enum")
    #expect(pointer(try rejection(#"{"type": "object", "properties": {"s": {"type": "string", "enum": []}}, "required": [], "additionalProperties": false}"#))
            == "unsupportedSchema at /properties/s/enum")
    #expect(pointer(try rejection(#"{"type": "object", "properties": {"s": {"type": "string", "minimum": 1}}, "required": [], "additionalProperties": false}"#))
            == "unsupportedSchema at /properties/s/minimum")
    #expect(pointer(try rejection(#"{"type": "object", "properties": {"a/b~": {"type": "string", "x": 1}}, "required": [], "additionalProperties": false}"#))
            == "unsupportedSchema at /properties/a~1b~0/x")
}

@Test func generationProfileRequiresClosedObjectsWithExistingRequiredNames() throws {
    // The root must be an object, and every object must be closed.
    #expect(pointer(try rejection(#"{"type": "string"}"#)) == "unsupportedSchema")
    #expect(pointer(try rejection(#"{"type": "object", "properties": {}, "required": []}"#)) == "unsupportedSchema")
    #expect(pointer(try rejection(#"{"type": "object", "properties": {}, "required": [], "additionalProperties": true}"#)) == "unsupportedSchema")
    #expect(pointer(try rejection(#"{"type": "object", "properties": {"a": {"type": "string"}}, "required": ["b"], "additionalProperties": false}"#))
            == "unsupportedSchema at /required")
    #expect(pointer(try rejection(#"{"type": "object", "properties": {"a": {"type": "string"}}, "required": ["a", "a"], "additionalProperties": false}"#))
            == "unsupportedSchema at /required")
    #expect(pointer(try rejection(#"{"type": "object", "properties": {"a": {"type": "string"}, "b": {"type": "string"}}, "required": [], "additionalProperties": false, "x-order": ["a"]}"#))
            == "unsupportedSchema at /x-order")
    #expect(pointer(try rejection(#"{"type": "object", "properties": {"": {"type": "string"}}, "required": [], "additionalProperties": false}"#))
            == "unsupportedSchema at /properties/")
    #expect(pointer(try rejection(#"{"type": "object", "properties": {"größe": {"type": "string"}}, "required": [], "additionalProperties": false}"#))
            == "unsupportedSchema at /properties/größe")
}

@Test func generationProfileAdmitsOnlyAcyclicLocalObjectReferences() throws {
    let nested = #"""
    {"type": "object", "$defs": {"Author": {"type": "object", "properties": {"name": {"type": "string"}},
       "required": ["name"], "additionalProperties": false}},
     "properties": {"author": {"$ref": "#/$defs/Author"}, "editors": {"type": "array", "items": {"$ref": "#/$defs/Author"}}},
     "required": ["author"], "additionalProperties": false}
    """#
    try JSONGenerationSchemaProfile.check(schema(nested))

    let cyclic = #"""
    {"type": "object", "$defs": {"Node": {"type": "object", "properties": {"next": {"$ref": "#/$defs/Node"}},
       "required": [], "additionalProperties": false}},
     "properties": {"head": {"$ref": "#/$defs/Node"}}, "required": [], "additionalProperties": false}
    """#
    #expect(pointer(try rejection(cyclic)) == "cyclicReference at /properties/head/properties/next/$ref")

    let unused = #"""
    {"type": "object", "$defs": {"Unused": {"type": "object", "properties": {}, "required": [], "additionalProperties": false}},
     "properties": {}, "required": [], "additionalProperties": false}
    """#
    #expect(pointer(try rejection(unused)) == "unusedDefinition at /$defs/Unused")

    let remote = #"""
    {"type": "object", "$defs": {"A": {"type": "object", "properties": {}, "required": [], "additionalProperties": false}},
     "properties": {"a": {"$ref": "https://example.com/a.json"}}, "required": [], "additionalProperties": false}
    """#
    #expect(try rejection(remote)?.reason == .invalidReference)

    let scalarTarget = #"""
    {"type": "object", "$defs": {"S": {"type": "string"}},
     "properties": {"s": {"$ref": "#/$defs/S"}}, "required": [], "additionalProperties": false}
    """#
    #expect(pointer(try rejection(scalarTarget)) == "invalidReference at /properties/s/$ref")

    let siblings = #"""
    {"type": "object", "$defs": {"A": {"type": "object", "properties": {}, "required": [], "additionalProperties": false}},
     "properties": {"a": {"$ref": "#/$defs/A", "description": "x"}}, "required": [], "additionalProperties": false}
    """#
    #expect(pointer(try rejection(siblings)) == "invalidReference at /properties/a/$ref")

    let nestedDefinitions = #"""
    {"type": "object", "properties": {"a": {"type": "object", "$defs": {}, "properties": {}, "required": [],
       "additionalProperties": false}}, "required": [], "additionalProperties": false}
    """#
    #expect(pointer(try rejection(nestedDefinitions)) == "unsupportedSchema at /properties/a/$defs")
}

@Test func generationProfileBoundsDepthAndWork() throws {
    var text = #"{"type": "string"}"#
    for _ in 0..<15 { text = #"{"type": "array", "items": "# + text + "}" }
    let deepest = #"{"type": "object", "properties": {"a": "# + text + #"}, "required": [], "additionalProperties": false}"#
    let failure = try #require(try rejection(deepest))
    #expect(failure.reason == .unsupportedSchema)
    #expect(failure.location.count == 17)
    var allowed = #"{"type": "string"}"#
    for _ in 0..<14 { allowed = #"{"type": "array", "items": "# + allowed + "}" }
    try JSONGenerationSchemaProfile.check(schema(#"{"type": "object", "properties": {"a": "# + allowed + #"}, "required": [], "additionalProperties": false}"#))

    var limits = JSONLimits.balanced
    limits[.workUnits] = 50
    #expect(throws: JSONFailure.self) { try JSONGenerationSchemaProfile.check(schema(recipe), limits: limits) }
}

@Test func authoredDSLSchemasCanTargetTheGenerationProfile() throws {
    let document = try JSONObjectSchema {
        JSONProperty("name", required: true) { JSONStringSchema().description("Display name") }
        JSONProperty("minutes") { JSONIntegerSchema().minimum(1) }
    }
    .additionalProperties(false)
    .document()
    try JSONGenerationSchemaProfile.check(document.raw)
}

@Test func generationFailureDescriptionsAndReasonsAreStable() {
    #expect(JSONGenerationFailure(.changedValue).description == "changedValue")
    #expect(JSONGenerationFailure(.unsupportedSchema, location: [.key(JSONKey("items")), .index(2)]).description
            == "unsupportedSchema at /items/2")
    #expect(JSONGenerationFailure.Reason(rawValue: "later") != .frameworkRejected)
    #expect(JSONGenerationFailure.Reason.incompleteContent.description == "incompleteContent")
}
