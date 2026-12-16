import JSON
import JSONSchema
import JSONSchemaDSL
import JSONValueDSL
// SPDX-License-Identifier: Apache-2.0
import Testing

private func parity(
    _ declaration: JSONSchemaDocument, _ text: String,
    valid: [String], invalid: [String], registry: JSONSchemaRegistry = .empty
) throws {
    let handwritten = try JSONSchemaDocument(JSONParser().parse(text))
    #expect(try JSONComparison.equals(declaration.raw, handwritten.raw))
    let compiler = JSONSchemaCompiler()
    let authored = try compiler.compile(declaration, registry: registry)
    let manual = try compiler.compile(handwritten, registry: registry)
    let validator = JSONSchemaValidator(options: .init(collectAnnotations: true))
    for (instances, expected) in [(valid, true), (invalid, false)] {
        for text in instances {
            let instance = try JSONParser().parse(text)
            let a = try validator.validate(instance, against: authored)
            let b = try validator.validate(instance, against: manual)
            #expect(a.isValid == expected)
            #expect(a.isValid == b.isValid)
            #expect(a.annotations.map(\.value) == b.annotations.map(\.value))
            #expect(a.annotations.map(\.keywordLocation) == b.annotations.map(\.keywordLocation))
        }
    }
}

private func duplicate(_ body: () throws -> Void) throws {
    do {
        try body()
        Issue.record("Exact duplicate declaration must throw")
    } catch let error as JSONFailure {
        #expect(error.category == .syntax && error.code == .duplicateKey)
        #expect(error.resource == nil)
    }
}

@Test func dslV01ExactIntegersIncludeBoth128BitBoundaries() throws {
    let value = try JSON.makeObject {
        JSONField("large", UInt64(9_007_199_254_740_993))
        JSONField("signed", Int128.min)
        JSONField("unsigned", UInt128.max)
    }
    let expected = try JSONParser().parse(
        "{\"large\":9007199254740993,\"signed\":\(Int128.min),\"unsigned\":\(UInt128.max)}")
    #expect(value == expected)
    #expect(try #require(value.objectValue?["signed"]?.numberValue).integer(as: Int128.self) == Int128.min)
    #expect(
        try #require(value.objectValue?["unsigned"]?.numberValue).integer(as: UInt128.self) == UInt128.max)
}

@Test func dslV02ExactDecimalLexemeAndMultipleOfNeverUseEpsilon() throws {
    let tenth = try JSONNumber(parsing: "1.00e-1")
    let value = try JSON.makeObject { JSONField("n", exactNumber: tenth) }
    #expect(try #require(value.objectValue?["n"]?.numberValue).numericText(style: .preserved) == "1.00e-1")
    let schema = try JSONNumberSchema().minimum(tenth).multipleOf(tenth).maximum(2).document()
    try parity(
        schema, #"{"type":"number","minimum":1.00e-1,"multipleOf":1.00e-1,"maximum":2}"#,
        valid: ["0.1", "0.3", "2"], invalid: ["0.0999999999999999999999", "0.3000000000000000000001", "2.1"])
}

@Test func dslV04EveryExactDuplicateTableRejects() throws {
    try duplicate {
        _ = try JSON.makeObject {
            JSONField("same", 1)
            JSONField("same", 2)
        }
    }
    try duplicate {
        _ = try JSONAnySchema().title("a").title("b").document()
    }
    try duplicate {
        _ = try JSONObjectSchema {
            JSONProperty("id") { JSONAnySchema() }
            JSONProperty("id") { JSONAnySchema() }
        }
        .document()
    }
    try duplicate {
        _ = try JSONAnySchema().definition("id", JSONAnySchema()).definition("id", JSONAnySchema()).document()
    }
    try duplicate {
        _ = try JSONAnySchema().patternProperty("x", JSONAnySchema()).patternProperty("x", JSONAnySchema())
            .document()
    }
    try duplicate {
        _ = try JSONAnySchema().dependentSchema("x", JSONAnySchema()).dependentSchema("x", JSONAnySchema())
            .document()
    }
    try duplicate {
        _ = try JSONAnySchema().dependentRequired("x", requires: ["a"]).dependentRequired("x", requires: ["b"])
            .document()
    }
    try duplicate {
        _ = try JSONAnySchema().vocabulary([("https://e.test/v", false), ("https://e.test/v", false)]).document()
    }
}

@Test func dslV05ScalarKeysLiteralPathsOrderAndEquality() throws {
    let value = try JSON.makeObject {
        JSONField("é", 1)
        JSONField("e\u{301}", 2)
        JSONField("a/b~.c", 3)
        JSONField("", .null)
    }
    let object = try #require(value.objectValue)
    #expect(
        object.members.map { Array($0.key.string.unicodeScalars) }
            == ["é", "e\u{301}", "a/b~.c", ""].map { Array($0.unicodeScalars) })
    #expect(object["é"] == 1 && object["e\u{301}"] == 2)
    #expect(try JSONPointer(parsing: "/a~1b~0.c").resolve(in: value) == 3)
    let reversed = try JSON.makeObject {
        JSONField("", .null)
        JSONField("a/b~.c", 3)
        JSONField("e\u{301}", 2)
        JSONField("é", 1)
    }
    #expect(value == reversed)
    #expect(try JSONWriter().writeString(value) != JSONWriter().writeString(reversed))
    let schema = try JSONObjectSchema {
        JSONProperty("é", required: true) { JSONAnySchema().constant(1) }
        JSONProperty("e\u{301}", required: true) { JSONAnySchema().constant(2) }
    }
    .document()
    try parity(
        schema,
        #"{"type":"object","properties":{"é":{"const":1},"e\u0301":{"const":2}},"required":["é","e\u0301"]}"#,
        valid: [#"{"é":1,"e\u0301":2}"#], invalid: [#"{"é":1}"#, #"{"é":2,"e\u0301":1}"#])
}

@Test func dslV06ConditionalOmissionHasNoSubstituteValue() throws {
    let include = false
    let value = try JSON.makeObject {
        if include { JSONField("missing", .null) }
        JSONField("null", .null)
    }
    #expect(try value.presence(of: "missing") == .absent)
    #expect(try value.presence(of: "null") == .null)
    let schema = try JSONObjectSchema {
        if include { JSONProperty("missing", required: true) { JSONBooleanLiteralSchema(false) } }
    }
    .document()
    try parity(schema, #"{"type":"object"}"#, valid: ["{}", #"{"missing":1}"#], invalid: ["null"])
}

@Test func dslV07OnlyExplicitElementsExpand() throws {
    let one = try JSON.makeArray {
        JSONElement.array {
            JSONElement(1)
            JSONElement(2)
        }
        JSONElement(.array([3, 4]))
    }
    let expanded = try JSON.makeArray { JSONElements(contentsOf: [.array([1, 2]), 3, 4]) }
    #expect(one == (try JSONParser().parse("[[1,2],[3,4]]")))
    #expect(expanded == (try JSONParser().parse("[[1,2],3,4]")))
}

@Test func dslV08And09FalseTrueEmptyAndNullRemainDistinct() throws {
    let rejecting = try JSONBooleanLiteralSchema(false).document()
    let accepting = try JSONBooleanLiteralSchema(true).document()
    let empty = try JSONAnySchema().document()
    #expect(rejecting.raw == .boolean(false) && accepting.raw == .boolean(true))
    #expect(empty.raw.objectValue?.isEmpty == true && empty.raw != rejecting.raw && empty.raw != .null)
    try parity(rejecting, "false", valid: [], invalid: ["null", "{}", "false", "0"])
    try parity(accepting, "true", valid: ["null", "{}", "false", "0"], invalid: [])
    try parity(empty, "{}", valid: ["null", "{}", "false", "0"], invalid: [])
    #expect(throws: JSONSchemaCompilationFailure.self) { try JSONSchemaDocument(.null) }
}

@Test func dslV10RequirednessIsOnlyExplicit() throws {
    let optional = try JSONAnySchema().property("n", JSONIntegerSchema()).document()
    let required = try JSONAnySchema().property("n", required: true, JSONIntegerSchema()).document()
    try parity(
        optional, #"{"properties":{"n":{"type":"integer"}}}"#, valid: ["{}", #"{"n":1}"#],
        invalid: [#"{"n":"1"}"#])
    try parity(
        required, #"{"properties":{"n":{"type":"integer"}},"required":["n"]}"#, valid: [#"{"n":1}"#],
        invalid: ["{}", #"{"n":null}"#])
}

@Test func dslV11DefaultAndUnknownMetadataNeverMutateInstances() throws {
    let schema = try JSONAnySchema()
        .property("n", JSONIntegerSchema().defaultValue(7))
        .keyword("x-note", "A declaration, not an instruction")
        .document()
    let instance = try JSON.makeObject {}
    let result = try JSONSchemaValidator().validate(instance, against: JSONSchemaCompiler().compile(schema))
    #expect(result.isValid && instance.objectValue?.isEmpty == true)
    let property = try schema.node(at: JSONPointer(parsing: "/properties/n"))
    #expect(try property.declaration(of: "default") == .value(7))
    #expect(
        try schema.node().declaration(of: "x-note") == .value(.string("A declaration, not an instruction")))
}

@Test func dslV12FormatPolicyStaysWithValidator() throws {
    let schema = try JSONStringSchema().format(.email).document()
    let plan = try JSONSchemaCompiler().compile(schema)
    let annotation = try JSONSchemaValidator(options: .init(collectAnnotations: true)).validate(
        "bad", against: plan)
    #expect(annotation.isValid)
    #expect(
        annotation.annotations.contains { $0.keyword == JSONKey("format") && $0.value == .string("email") })
    #expect(
        try !JSONSchemaValidator(options: .init(formatAssertion: true)).validate("bad", against: plan).isValid
    )
    #expect(
        try JSONSchemaValidator(options: .init(formatAssertion: true)).validate(
            "person@example.test", against: plan
        ).isValid)
}

@Test func dslV13AlternativesAndConditionalsPreserveDeclarations() throws {
    let schema = try JSONAllOf {
        JSONIntegerSchema()
        JSONAnySchema().minimum(0)
    }
    .anyOf {
        JSONAnySchema().multipleOf(2)
        JSONAnySchema().constant(3)
    }
    .oneOf {
        JSONBooleanLiteralSchema(false)
        JSONBooleanLiteralSchema(true)
    }
    .conditional(
        if: JSONAnySchema().minimum(10), then: JSONAnySchema().maximum(12), else: JSONAnySchema().maximum(6))
    .not(JSONAnySchema().constant(4))
    .document()
    try parity(
        schema,
        #"{"allOf":[{"type":"integer"},{"minimum":0}],"anyOf":[{"multipleOf":2},{"const":3}],"oneOf":[false,true],"if":{"minimum":10},"then":{"maximum":12},"else":{"maximum":6},"not":{"const":4}}"#,
        valid: ["0", "2", "3", "6", "10", "12"], invalid: ["-2", "1", "4", "8", "14", "0.1"])
}

@Test func dslV14PointerAnchorAndNestedIdentifierUseCompiler() throws {
    let schema = try JSONAnySchema()
        .identifier("https://e.test/root")
        .definition("a/b~", JSONIntegerSchema().anchor("small"))
        .definition("child", JSONIntegerSchema().identifier("child"))
        .allOf {
            JSONReference("#/$defs/a~1b~0")
            JSONReference("#sm%61ll")
            JSONReference("child")
        }
        .document()
    try parity(
        schema,
        ##"{"$id":"https://e.test/root","$defs":{"a/b~":{"type":"integer","$anchor":"small"},"child":{"type":"integer","$id":"child"}},"allOf":[{"$ref":"#/$defs/a~1b~0"},{"$ref":"#sm%61ll"},{"$ref":"child"}]}"##,
        valid: ["1"], invalid: ["\"1\"", "1.1"])
}

@Test func dslV14DynamicScopeAndOfflineRegistryAreUnmodified() throws {
    let base = try JSONObjectSchema {
        JSONProperty("child") { JSONAnySchema().dynamicReference("#node") }
    }
    .identifier("https://e.test/tree")
    .dynamicAnchor("node")
    .document()
    let resource = try JSONSchemaDocument(base.raw, retrievalURI: JSONSchemaURI("https://e.test/tree"))
    let registry = try JSONSchemaRegistry(documents: [resource])
    let schema = try JSONAnySchema()
        .identifier("https://e.test/strict")
        .dynamicAnchor("node")
        .reference("https://e.test/tree")
        .unevaluatedProperties(false)
        .document()
    try parity(
        schema,
        ##"{"$id":"https://e.test/strict","$dynamicAnchor":"node","$ref":"https://e.test/tree","unevaluatedProperties":false}"##,
        valid: ["{}", #"{"child":{}}"#], invalid: [#"{"extra":1}"#, #"{"child":{"extra":1}}"#],
        registry: registry)
    do {
        _ = try JSONSchemaCompiler().compile(schema)
        Issue.record("Offline resource must be explicitly supplied")
    } catch let error as JSONSchemaCompilationFailure { #expect(error.category == .missingResource) }
}

@Test func dslV15RequiredUnknownVocabularyRemainsAnOperationalFailure() throws {
    let meta = try JSONAnySchema()
        .identifier("https://e.test/dialect")
        .schemaURI("https://json-schema.org/draft/2020-12/schema")
        .vocabulary([("https://e.test/unknown-vocabulary", true)])
        .document()
    let registry = try JSONSchemaRegistry(documents: [
        JSONSchemaDocument(meta.raw, retrievalURI: JSONSchemaURI("https://e.test/dialect"))
    ])
    let schema = try JSONAnySchema().schemaURI("https://e.test/dialect").keyword("custom", .null).document()
    do {
        _ = try JSONSchemaCompiler().compile(schema, registry: registry)
        Issue.record("Required unknown vocabulary must throw")
    } catch let error as JSONSchemaCompilationFailure { #expect(error.category == .vocabulary) }
}

@Test func dslV16MalformedBoundsAndEmptyAlternativesAreNotRepaired() throws {
    let malformed = [
        try JSONAnySchema().minLength(-1).document(),
        try JSONAnySchema().multipleOf(0).document(),
        try JSONOneOf {}.document(),
        try JSONAnySchema().required("same", "same").document(),
        try JSONObjectSchema { JSONProperty("same", required: true) { JSONAnySchema() } }.required("same").document(),
    ]
    for declaration in malformed {
        do {
            _ = try JSONSchemaCompiler().compile(declaration)
            Issue.record("Malformed declaration must fail compilation")
        } catch let error as JSONSchemaCompilationFailure {
            #expect(error.category == .schemaSyntax || error.category == .metaSchema)
        }
    }
    let huge = try JSONNumber(parsing: "1e100")
    let schema = try JSONIntegerSchema().minimum(huge).document()
    try parity(
        schema, #"{"type":"integer","minimum":1e100}"#, valid: ["1e100"],
        invalid: ["99999999999999999999999999999999999999999999"])
}

@Test func dslV17ContainsAndUnevaluatedAnnotationsRemainEngineOwned() throws {
    let schema = try JSONAnySchema()
        .contains(JSONIntegerSchema())
        .minContains(1)
        .maxContains(2)
        .unevaluatedItems(allowsAll: false)
        .document()
    try parity(
        schema, #"{"contains":{"type":"integer"},"minContains":1,"maxContains":2,"unevaluatedItems":false}"#,
        valid: ["[1]", "[1,2]"], invalid: ["[]", "[1,2,3]", #"[1,"x"]"#])
    let plan = try JSONSchemaCompiler().compile(schema)
    let report = try JSONSchemaValidator(options: .init(collectAnnotations: true)).validate(
        .array([1, 2]), against: plan)
    #expect(report.annotations.contains { $0.keyword == JSONKey("contains") && $0.value == .array([0, 1]) })
}

@Test func dslV17SuccessfulAnyOfBranchesUnionEvaluatedProperties() throws {
    let schema = try JSONAnyOf {
        JSONAnySchema().property("a", required: true, JSONIntegerSchema())
        JSONAnySchema().property("b", required: true, JSONStringSchema())
    }
    .unevaluatedProperties(false)
    .document()
    try parity(
        schema,
        #"{"anyOf":[{"properties":{"a":{"type":"integer"}},"required":["a"]},{"properties":{"b":{"type":"string"}},"required":["b"]}],"unevaluatedProperties":false}"#,
        valid: [#"{"a":1}"#, #"{"b":"yes"}"#, #"{"a":1,"b":"yes"}"#],
        invalid: ["{}", #"{"a":1,"b":2}"#, #"{"a":1,"extra":1}"#])
}

@Test func dslV20AdditionalKeywordShapeAndScalarLengthParity() throws {
    let schema = try JSONStringSchema()
        .nullable()
        .minLength(2)
        .maxLength(3)
        .examples(["e\u{301}", .null])
        .readOnly()
        .writeOnly(false)
        .deprecated(false)
        .contentEncoding("base64")
        .contentMediaType("text/plain")
        .contentSchema(JSONStringSchema())
        .document()
    try parity(
        schema,
        #"{"type":["string","null"],"minLength":2,"maxLength":3,"examples":["e\u0301",null],"readOnly":true,"writeOnly":false,"deprecated":false,"contentEncoding":"base64","contentMediaType":"text/plain","contentSchema":{"type":"string"}}"#,
        valid: ["null", #""e\u0301""#, #""abc""#], invalid: [#""é""#, #""abcd""#, "1"])
}

// Draft 2020-12 validation section 6.1.2 recommends nonempty enum arrays but
// does not require them. Preserve the real compiler's empty-set behavior.
@Test func dslEmptyEnumCompilesAndRejectsEveryInstance() throws {
    let schema = try JSONAnySchema().enumValues([]).document()
    try parity(schema, #"{"enum":[]}"#, valid: [], invalid: ["null", "true", "1", "[]", "{}", #""text""#])
}

@Test func dslNumericObjectAndDependencyFactoriesMatchWrittenVocabulary() throws {
    let schema = try JSONObjectSchema {
        JSONProperty("n") {
            JSONIntegerSchema().minimum(0).maximum(10).exclusiveMinimum(0).exclusiveMaximum(10).multipleOf(3)
        }
        JSONProperty("flag") { JSONBooleanSchema() }
    }
    .minProperties(1).maxProperties(3)
    .propertyNames(JSONAnySchema().pattern("^[a-z]"))
    .patternProperty("^x-", JSONStringSchema())
    .dependentRequired("n", requires: ["flag"])
    .dependentSchema("flag", JSONAnySchema().required("n"))
    .additionalProperties(false)
    .document()
    try parity(schema, #"{"type":"object","properties":{"n":{"type":"integer","minimum":0,"maximum":10,"exclusiveMinimum":0,"exclusiveMaximum":10,"multipleOf":3},"flag":{"type":"boolean"}},"minProperties":1,"maxProperties":3,"propertyNames":{"pattern":"^[a-z]"},"patternProperties":{"^x-":{"type":"string"}},"dependentRequired":{"n":["flag"]},"dependentSchemas":{"flag":{"required":["n"]}},"additionalProperties":false}"#,
               valid: [#"{"n":3,"flag":false}"#, #"{"n":9,"flag":true,"x-one":"yes"}"#],
               invalid: ["{}", #"{"n":3}"#, #"{"flag":true}"#, #"{"n":0,"flag":true}"#, #"{"n":10,"flag":true}"#, #"{"n":3,"flag":true,"x-a":1}"#, #"{"n":3,"flag":true,"other":1}"#, #"{"n":3,"flag":true,"x-a":"a","x-b":"b"}"#])
}

@Test func dslSchemaValuedApplicatorsAndRawBooleanEscapePreserveMeaning() throws {
    let schema = try JSONArraySchema().minItems(1).maxItems(3).uniqueItems()
        .prefixItems { JSONStringSchema() }
        .items(JSONIntegerSchema())
        .unevaluatedItems(JSONIntegerSchema())
        .document()
    try parity(schema, #"{"type":"array","minItems":1,"maxItems":3,"uniqueItems":true,"prefixItems":[{"type":"string"}],"items":{"type":"integer"},"unevaluatedItems":{"type":"integer"}}"#,
               valid: [#"["first"]"#, #"["first",1,2]"#], invalid: ["[]", #"["first",1,1]"#, #"["first","second"]"#, #"["first",1,2,3]"#])
    let object = try JSONObjectSchema().additionalProperties(JSONIntegerSchema()).unevaluatedProperties(JSONIntegerSchema()).document()
    try parity(object, #"{"type":"object","additionalProperties":{"type":"integer"},"unevaluatedProperties":{"type":"integer"}}"#,
               valid: ["{}", #"{"anything":1}"#], invalid: [#"{"anything":"1"}"#])
    let noNames = try JSONAnySchema().propertyNames(JSONBooleanLiteralSchema(false)).document()
    try parity(noNames, #"{"propertyNames":false}"#, valid: ["{}", "null"], invalid: [#"{"name":1}"#])
}
