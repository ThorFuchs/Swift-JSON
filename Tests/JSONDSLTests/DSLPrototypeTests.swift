import JSON
import JSONDSLCore
import JSONSchema
import JSONSchemaDSL
import JSONValueDSL
// SPDX-License-Identifier: Apache-2.0
import Testing

@Suite struct DSLPrototypeTests {
    @Test func prototypeValueObjectNestedArrayConditionalAndLoop() throws {
        let addOptional = true
        let doc = try JSON.makeObject {
            JSONField("id", UInt64(9_007_199_254_740_993))
            JSONField("title", "A customer")
            JSONField("verified", true)
            if addOptional { JSONField("note", .null) }
            JSONField.array("tags") {
                JSONElement("one")
                JSONElement("two")
                JSONElement.array {
                    JSONElement(10)
                    JSONElement(20)
                }
                for i in 1...3 { JSONElement(i) }
            }
            JSONField.object("meta") {
                JSONField("kind", "demo")
                JSONField("active", false)
            }
        }
        let o = try #require(doc.objectValue)
        #expect((o.members.map { $0.key.string }) == (["id", "title", "verified", "note", "tags", "meta"]))
        #expect((o["note"]) == (.null))
        #expect((o["tags"]?.arrayValue?.count) == (6))
        #expect((o["tags"]?.arrayValue?[2].arrayValue?.count) == (2))
        #expect((o["meta"]?.objectValue?["kind"]) == (.string("demo")))
    }
    @Test func prototypeEmptyContainersAndNoFlattening() throws {
        let value = try JSON.makeObject {
            JSONField.object("empty") {}
            JSONField.array("nested") {
                JSONElement.array { JSONElement(1) }
            }
        }
        #expect((value.objectValue?["empty"]?.objectValue?.members.count) == (0))
        let a = try #require(value.objectValue?["nested"]?.arrayValue)
        #expect((a.count) == (1))
        #expect((a[0].arrayValue?.count) == (1))
    }
    @Test func prototypeConditionalAbsenceIsNotNull() throws {
        let show = false
        let doc = try JSON.makeObject {
            JSONField("a", 1)
            if show { JSONField("b", .null) }
        }
        #expect((doc.objectValue?["b"]) == nil)
        #expect((doc.objectValue?.members.count) == (1))
    }
    @Test func prototypeChoiceAndExplicitFlatten() throws {
        let simple = false
        let doc = try JSON.makeArray {
            JSONElement("initial")
            if simple { JSONElement(1) } else { JSONElement(2) }
            JSONElements(contentsOf: [3, 4])
        }
        let a = try #require(doc.arrayValue)
        #expect((a.count) == (4))
        #expect((a[1]) == (.number(JSONNumber(integer: 2))))
    }
    @Test func prototypeDuplicateValueKeysMustThrow() throws {
        #expect(throws: JSONFailure.self) {
            try JSON.makeObject {
                JSONField("name", "first")
                JSONField("name", "second")
            }
        }
    }
    @Test func prototypeUnicodeScalarDistinctKeysRemainDistinct() throws {
        let a = "\u{e9}"
        let b = "e\u{301}"
        #expect((a) == (b))  // Swift canonical String equality: demonstration of trap.
        let obj = try JSON.makeObject {
            JSONField(a, 1)
            JSONField(b, 2)
        }
        #expect((obj.objectValue?.members.count) == (2))
        #expect(!(JSONKey(a) == JSONKey(b)))
    }
    @Test func prototypeSchemaRichDraft202012Shape() throws {
        let schema = try JSONObjectSchema {
            JSONProperty("id", required: true) { JSONReference("#/$defs/ID") }
            JSONProperty("name", required: true) {
                JSONStringSchema().minLength(2).maxLength(100).pattern("^[^0-9]+$")
            }
            JSONProperty("state") {
                JSONAnySchema().enumValues(["new", "active", "closed"]).defaultValue("new")
            }
            JSONProperty("orders") {
                JSONArraySchema(of: JSONIntegerSchema().minimum(0)).minItems(0).uniqueItems()
            }
            JSONProperty("sentinel") { JSONBooleanLiteralSchema(false) }
        }
        .schemaURI("https://json-schema.org/draft/2020-12/schema")
        .identifier("https://example.test/customer")
        .title("Customer")
        .description("Demo shape")
        .minProperties(1)
        .maxProperties(12)
        .patternProperty("^x-", JSONStringSchema())
        .dependentRequired("card", requires: ["billingAddress"])
        .dependentSchema("country", JSONObjectSchema())
        .propertyNames(JSONStringSchema())
        .additionalProperties(false)
        .unevaluatedProperties(false)
        .definition("ID", JSONIntegerSchema().minimum(0))
        .keyword("x-internal-note", "preserved")
        .document()
        let obj = try #require(schema.raw.objectValue)
        #expect((obj["type"]) == (.string("object")))
        #expect((obj["properties"]?.objectValue?.members.count) == (5))
        #expect((obj["required"]) == (.array(["id", "name"])))
        #expect((obj["$defs"]?.objectValue?.members.count) == (1))
        #expect((obj["x-internal-note"]) == (.string("preserved")))
        #expect((obj["dependentRequired"]?.objectValue?.members.count) == (1))
        #expect((obj.members.prefix(3).map { $0.key.string }) == (["type", "properties", "required"]))
        let plan = try JSONSchemaCompiler().compile(schema)
        #expect(
            try JSONSchemaValidator().validate(JSONParser().parse(#"{"id":1,"name":"Ada"}"#), against: plan)
                .isValid)
        #expect(
            try !JSONSchemaValidator().validate(JSONParser().parse(#"{"id":-1,"name":"Ada"}"#), against: plan)
                .isValid)
        #expect(
            try !JSONSchemaValidator().validate(JSONParser().parse(#"{"id":1}"#), against: plan).isValid)
    }
    @Test func prototypeArrayCompositionConditionalAndBooleanSchema() throws {
        let include = true
        let schema = try JSONArraySchema()
            .prefixItems {
                JSONStringSchema()
                JSONBooleanLiteralSchema(false)
                if include { JSONNumberSchema() }
            }
            .contains(JSONStringSchema())
            .minContains(1)
            .maxContains(3)
            .unevaluatedItems(allowsAll: false)
            .anyOf {
                JSONArraySchema().minItems(1)
                JSONBooleanLiteralSchema(true)
            }
            .oneOf {
                JSONBooleanLiteralSchema(false)
                JSONBooleanLiteralSchema(true)
            }
            .allOf {
                JSONBooleanLiteralSchema(true)
                JSONArraySchema().maxItems(10)
            }
            .not(JSONNullSchema())
            .conditional(
                if: JSONArraySchema().minItems(2),
                then: JSONArraySchema().minItems(3),
                else: JSONArraySchema().minItems(1))
            .document()
        let obj = try #require(schema.raw.objectValue)
        #expect((obj["prefixItems"]?.arrayValue?.count) == (3))
        #expect((obj["oneOf"]?.arrayValue?.count) == (2))
        #expect((obj["allOf"]?.arrayValue?.count) == (2))
        #expect((obj["then"]) != nil && (obj["else"]) != nil)
        let plan = try JSONSchemaCompiler().compile(schema)
        #expect(try JSONSchemaValidator().validate(.array(["ok"]), against: plan).isValid)
        #expect(try !JSONSchemaValidator().validate(.array(["ok", 1]), against: plan).isValid)
    }
    @Test func prototypeSchemaVocabularyAndAnnotations() throws {
        let c = try JSONStringSchema()
            .vocabulary([("https://example.test/v", true)])
            .anchor("hello")
            .dynamicAnchor("node")
            .dynamicReference("#node")
            .comment("not an assertion")
            .format(.email)
            .contentEncoding("base64")
            .contentMediaType("text/plain")
            .contentSchema(JSONStringSchema())
            .examples(["Ada", "Grace"])
            .deprecated()
            .readOnly()
            .writeOnly(false)
            .document()
        #expect((c.raw.objectValue?["$vocabulary"]) != nil)
        #expect((c.raw.objectValue?["readOnly"]) == (.boolean(true)))
        #expect((c.raw.objectValue?["format"]) == (.string("email")))
        let plan = try JSONSchemaCompiler().compile(c)
        do {
            _ = try JSONSchemaValidator().validate("person@example.test", against: plan)
            Issue.record("Self dynamic reference is nonproductive, not invalidity")
        } catch let error as JSONSchemaEvaluationFailure {
            #expect(error.category == .nonproductiveReference)
        }
    }
    @Test func prototypeSchemaDuplicateKeywordsAndPropertiesFail() throws {
        #expect(throws: JSONFailure.self) {
            try JSONStringSchema().minLength(1).minLength(2).document()
        }
        #expect(throws: JSONFailure.self) {
            try JSONObjectSchema {
                JSONProperty("id") { JSONStringSchema() }
                JSONProperty("id") { JSONIntegerSchema() }
            }
            .document()
        }
    }
    @Test func prototypeSchemaGroupedKeywordsMergeOnce() throws {
        let schema = try JSONObjectSchema {
            JSONProperty("a", required: true) { JSONStringSchema() }
        }
        .property("b", required: true, JSONIntegerSchema())
        .required("c")
        .definition("x", JSONAnySchema())
        .definition("y", JSONBooleanLiteralSchema(true))
        .document()
        let obj = try #require(schema.raw.objectValue)
        #expect((obj["required"]) == (.array(["a", "b", "c"])))
        #expect((obj["properties"]?.objectValue?.members.map { $0.key.string }) == (["a", "b"]))
        #expect((obj["$defs"]?.objectValue?.members.count) == (2))
        let nullable = try JSONStringSchema().nullable().document()
        #expect((nullable.raw.objectValue?["type"]) == (.array(["string", "null"])))
    }
    @Test func prototypeSchemaConditionalsAndLoopsDoNotEmitFalseSchemas() throws {
        let shouldInclude = false
        let schema = try JSONObjectSchema {
            for name in ["alpha", "beta"] { JSONProperty(name) { JSONStringSchema() } }
            if shouldInclude { JSONProperty("absent", required: true) { JSONBooleanLiteralSchema(false) } }
        }
        .document()
        let props = try #require(schema.raw.objectValue?["properties"]?.objectValue)
        #expect((props.members.map { $0.key.string }) == (["alpha", "beta"]))
        #expect((props["absent"]) == nil)
        #expect((schema.raw.objectValue?["required"]) == nil)
    }
    @Test func prototypeSchemaBooleanRoot() throws {
        let accepting = try JSONBooleanLiteralSchema(true).document()
        let rejecting = try JSONBooleanLiteralSchema(false).document()
        #expect((accepting.raw) == (.boolean(true)))
        #expect((rejecting.raw) == (.boolean(false)))
        #expect(try JSONAnySchema().document().raw == .object(JSONObject()))
    }
    @Test func prototypeExactDecimalInputShape() throws {
        let exact = try JSONNumber(parsing: "0.1")
        let value = try JSON.makeObject { JSONField("decimal", exactNumber: exact) }
        #expect((value.objectValue?["decimal"]) == (.number(exact)))
        let zero = try JSONNumber(parsing: "0.0")
        let schema = try JSONNumberSchema().multipleOf(exact).minimum(zero).document()
        #expect((schema.raw.objectValue?["multipleOf"]) == (.number(exact)))
    }
    @Test func prototypePrototypeCapacityAndDepthPreflight() throws {
        var limit = JSONLimits.balanced
        limit[.maxDepth] = 12
        limit[.arrayItems] = 2
        limit[.objectMembers] = 2
        #expect(throws: JSONFailure.self) {
            try JSON.makeArray(limits: limit) {
                JSONElement(1)
                JSONElement(2)
                JSONElement(3)
            }
        }
        #expect(throws: JSONFailure.self) {
            try JSON.makeObject(limits: limit) {
                JSONField("a", 1)
                JSONField("b", 2)
                JSONField("c", 3)
            }
        }
        var shallow = JSONLimits.balanced
        shallow[.maxDepth] = 1
        #expect(throws: JSONFailure.self) {
            try JSON.makeObject(limits: shallow) {
                JSONField.object("a") { JSONField.object("b") { JSONField("c", 1) } }
            }
        }
    }
    @Test func prototypeTypeBuilderNoConflationOfKeywordAndProperty() throws {
        let doc = try JSONObjectSchema {
            JSONProperty("empty") { JSONAnySchema() }
        }
        .document()
        #expect(
            (doc.raw.objectValue?["properties"]?.objectValue?["empty"]?.objectValue?.members.count) == (0))
    }
}
