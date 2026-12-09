// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONSchema
import Testing

// Independent public-JSON witnesses. Exact scalar identity is intentional:
// Swift String equality would collapse distinct Unicode pointer spellings.
private struct D02Witness: Equatable {
    let keyword: JSONKey
    let instance: JSONKey
    let absolute: JSONKey
    let payload: JSON
}
private func witness(_ keyword: String, _ instance: String, _ payload: JSON,
                     absolute: String? = nil) -> D02Witness {
    .init(keyword: JSONKey(keyword), instance: JSONKey(instance),
          absolute: JSONKey(absolute ?? "urn:swift-json:root#" + keyword), payload: payload)
}
private func oraclePlan(_ schema: String, registry: JSONSchemaRegistry = .empty) throws -> CompiledJSONSchema {
    try JSONSchemaCompiler().compile(JSONSchemaDocument(JSONParser().parse(schema)), registry: registry)
}
private func oracleOutput(_ schema: String, _ input: String, valid: Bool,
                          annotations: Bool = false) throws -> JSON {
    let plan = try oraclePlan(schema)
    let instance = try JSONParser().parse(input)
    let options = JSONSchemaOptions(output: .flag,collectAnnotations: annotations)
    let result = try JSONSchemaValidator(options: options).validateDetailed(instance,against: plan)
    #expect(result.isValid == valid && result.diagnosticsComplete)
    return try result.output()
}
private func oracleWitnesses(_ output: JSON, valid: Bool) throws -> [D02Witness] {
    let root = try #require(output.objectValue)
    #expect(root["valid"] == .boolean(valid))
    #expect(root["keywordLocation"] == .string("") && root["instanceLocation"] == .string(""))
    #expect(root["diagnosticsComplete"] == .boolean(true))
    let selected = valid ? "annotations" : "errors"
    let opposite = valid ? "errors" : "annotations"
    var pending = [output], result: [D02Witness] = []
    while let next = pending.popLast() {
        let object = try #require(next.objectValue)
        #expect(object["valid"] == .boolean(valid))
        #expect(object[opposite] == nil)
        #expect(object[valid ? "error" : "annotation"] == nil)
        let keyword = try #require(object["keywordLocation"]?.stringValue)
        let instance = try #require(object["instanceLocation"]?.stringValue)
        let absolute = try #require(object["absoluteKeywordLocation"]?.stringValue)
        if let payload = object[valid ? "annotation" : "error"] {
            if !valid { #expect(payload.stringValue?.isEmpty == false) }
            result.append(witness(keyword,instance,payload,absolute: absolute))
        } else if !valid {
            #expect(object[selected]?.arrayValue?.isEmpty == false)
        }
        if let collection = object[selected] {
            let children = try #require(collection.arrayValue)
            pending.append(contentsOf: children.reversed())
        }
    }
    return result
}

@Test func d02DetailedDynamicReferenceUsesActualResourceAndScope() throws {
    // The local anchor in the nested list is deliberately unconstrained.
    // The outer resource's dynamic anchor, not that lexical target, requires strings.
    let schema = ##"{"$id":"https://e.test/root","$ref":"list","$defs":{"actual":{"$dynamicAnchor":"items","type":"string"},"list":{"$id":"list","type":"array","items":{"$dynamicRef":"#items"},"$defs":{"lexical":{"$dynamicAnchor":"items"}}}}}"##
    let output = try oracleOutput(schema,#"["ok",42,true]"#,valid: false)
    let expected = try JSONParser().parse(#"{"valid":false,"keywordLocation":"","instanceLocation":"","absoluteKeywordLocation":"https://e.test/root#","diagnosticsComplete":true,"errors":[{"valid":false,"keywordLocation":"/$ref/items","instanceLocation":"","absoluteKeywordLocation":"https://e.test/list#/items","errors":[{"valid":false,"keywordLocation":"/$ref/items/$dynamicRef/type","instanceLocation":"/1","absoluteKeywordLocation":"https://e.test/root#/$defs/actual/type","error":"type"},{"valid":false,"keywordLocation":"/$ref/items/$dynamicRef/type","instanceLocation":"/2","absoluteKeywordLocation":"https://e.test/root#/$defs/actual/type","error":"type"}]}]}"#)
    #expect(output == expected)
    let valid = try oracleOutput(schema,#"["ok","also ok"]"#,valid: true)
    #expect(valid.objectValue?["annotations"] == .array([]))

    // Separate external-resource override. Removing the overriding anchor
    // produces a different verdict for the very same instance.
    let base = try JSONSchemaDocument(JSONParser().parse(##"{"$id":"https://e.test/base","$dynamicAnchor":"node","type":"object","properties":{"next":{"$dynamicRef":"#node"}}}"##),
                                      retrievalURI: JSONSchemaURI("https://e.test/base"))
    let registry = try JSONSchemaRegistry(documents: [base])
    let strict = try oraclePlan(#"{"$id":"https://e.test/strict","$dynamicAnchor":"node","$ref":"https://e.test/base","required":["mark"]}"#,registry: registry)
    let input = try JSONParser().parse(#"{"mark":1,"next":{}}"#)
    let validator = JSONSchemaValidator()
    let control = try JSONSchemaCompiler().compile(base)
    #expect(try validator.validateDetailed(input,against: control).isValid)
    let overridden = try validator.validateDetailed(input,against: strict)
    #expect(!overridden.isValid && overridden.diagnosticsComplete)
    let leaves = try oracleWitnesses(overridden.output(),valid: false)
    #expect(leaves == [
        witness("/$ref/properties/next/$dynamicRef/required","/next",.string("required"),absolute: "https://e.test/strict#/required")
    ])
}

@Test func d02DetailedRepeatedReferencesPreserveScalarExactLocationsAndMultiplicity() throws {
    let schema = #"{"$id":"https://e.test/parent","$defs":{"inner":{"$id":"https://e.test/inner","type":"number"}},"properties":{"é":{"$ref":"https://e.test/inner"},"e\u0301":{"$ref":"https://e.test/inner"},"a/b~":{"$ref":"https://e.test/inner"}}}"#
    let output = try oracleOutput(schema,#"{"é":null,"e\u0301":null,"a/b~":null}"#,valid: false)
    let witnesses = try oracleWitnesses(output,valid: false)
    let absolute = "https://e.test/inner#/type"
    #expect(witnesses == [
        witness("/properties/é/$ref/type","/é",.string("type"),absolute: absolute),
        witness("/properties/e\u{301}/$ref/type","/e\u{301}",.string("type"),absolute: absolute),
        witness("/properties/a~1b~0/$ref/type","/a~1b~0",.string("type"),absolute: absolute)
    ])
    #expect(Set(witnesses.map(\.instance)).count == 3)
    #expect(Set(witnesses.map(\.absolute)).count == 1)
    let groups = try #require(output.objectValue?["errors"]?.arrayValue)
    #expect(groups.count == 1)
    #expect(groups.first?.objectValue?["keywordLocation"] == .string("/properties"))
    #expect(groups.first?.objectValue?["errors"]?.arrayValue?.count == 3)
}

@Test func d02DetailedIndependentErrorDispositionMatrix() throws {
    // These expected errors are authored from applicator semantics, not from
    // the implementation or legacy's deliberately flatter Basic output.
    let cases: [(String,String,[D02Witness])] = [
        (#"{"allOf":[{"type":"number"},{"const":5}]}"#,"null",[
            witness("/allOf/0/type","",.string("type")), witness("/allOf/1/const","",.string("const"))]),
        (#"{"anyOf":[{"type":"number"},{"const":5}]}"#,"null",[
            witness("/anyOf/0/type","",.string("type")), witness("/anyOf/1/const","",.string("const"))]),
        (#"{"oneOf":[false,true,true]}"#,"null",[witness("/oneOf","",.string("oneOf"))]),
        (#"{"oneOf":[false,{"type":"number"}]}"#,"null",[
            witness("/oneOf/0","",.string("false schema")), witness("/oneOf/1/type","",.string("type"))]),
        (#"{"not":{"title":"must not survive"}}"#,"null",[witness("/not","",.string("not"))]),
        (#"{"if":false,"then":false,"else":{"type":"number"}}"#,"null",[witness("/else/type","",.string("type"))]),
        (#"{"properties":{"x":true},"patternProperties":{"x":{"type":"number"},"x$":{"const":3}}}"#,#"{"x":null}"#,[
            witness("/patternProperties/x/type","/x",.string("type")),
            witness("/patternProperties/x$/const","/x",.string("const"))]),
        (#"{"properties":{"trigger":true},"propertyNames":{"pattern":"^[a-z]+$"},"dependentSchemas":{"trigger":{"required":["missing"]}},"unevaluatedProperties":false}"#,#"{"trigger":true,"BAD":0}"#,[
            witness("/propertyNames/pattern","/BAD",.string("pattern")),
            witness("/dependentSchemas/trigger/required","",.string("required")),
            witness("/unevaluatedProperties","/BAD",.string("false schema"))]),
        (#"{"prefixItems":[true],"contains":{"type":"number"},"minContains":1,"unevaluatedItems":false}"#,#"["head",2,"tail"]"#,[
            witness("/unevaluatedItems","/2",.string("false schema"))]),
        (#"{"contains":{"type":"number"},"minContains":2}"#,"[null,1,null]",[
            witness("/contains","",.string("contains")),
            witness("/contains/type","/0",.string("type")),
            witness("/contains/type","/2",.string("type"))]),
        (#"{"contains":{"type":"number"},"maxContains":1}"#,"[1,null,2]",[
            witness("/contains","",.string("contains"))])
    ]
    for (schema,input,expected) in cases {
        for annotations in [false,true] {
            let output = try oracleOutput(schema,input,valid: false,annotations: annotations)
            let actual = try oracleWitnesses(output,valid: false)
            #expect(actual == expected,"\(schema) collectAnnotations=\(annotations)")
        }
    }
}

@Test func d02DetailedIndependentEvaluatedLocationAndAnnotationOracles() throws {
    let objectSchema = #"{"anyOf":[{"properties":{"x":{"title":"kept"}},"required":["x"]},{"properties":{"y":{"title":"discarded"}},"required":["missing"]}],"unevaluatedProperties":{"title":"remaining"}}"#
    let object = try oracleOutput(objectSchema,#"{"x":0,"y":1}"#,valid: true,annotations: true)
    let objectEvidence = try oracleWitnesses(object,valid: true)
    #expect(objectEvidence == [
        witness("/anyOf/0/properties","",.array([.string("x")])),
        witness("/anyOf/0/properties/x/title","/x",.string("kept")),
        witness("/unevaluatedProperties","",.array([.string("y")])),
        witness("/unevaluatedProperties/title","/y",.string("remaining"))
    ])
    let arraySchema = #"{"prefixItems":[true],"contains":{"type":"number","title":"match"},"unevaluatedItems":{"title":"remaining"}}"#
    let array = try oracleOutput(arraySchema,#"["head",2,"tail"]"#,valid: true,annotations: true)
    let arrayEvidence = try oracleWitnesses(array,valid: true)
    // The prefix aggregate is admitted at frame finish, not while dispatching
    // the successful annotation-free child. Compare occurrence identities
    // independently of the placement of that aggregate among siblings.
    let expected = [
        witness("/prefixItems","",0),
        witness("/contains","",.array([1])),
        witness("/contains/title","/1",.string("match")),
        witness("/unevaluatedItems","",true),
        witness("/unevaluatedItems/title","/2",.string("remaining"))
    ]
    #expect(arrayEvidence.count == expected.count)
    for entry in expected { #expect(arrayEvidence.filter { $0 == entry }.count == 1) }
    let noAnnotations = try oracleOutput(arraySchema,#"["head",2,"tail"]"#,valid: true)
    #expect(noAnnotations.objectValue?["annotations"] == .array([]))
}

private func oracleContainerDepth(_ root: JSON) -> UInt64 {
    var pending: [(JSON,UInt64)] = [(root,0)]
    var maximum: UInt64 = 0
    while let (value,parent) = pending.popLast() {
        if let object = value.objectValue {
            maximum = max(maximum,parent+1)
            for member in object { pending.append((member.value,parent+1)) }
        } else if let array = value.arrayValue {
            maximum = max(maximum,parent+1)
            for item in array { pending.append((item,parent+1)) }
        }
    }
    return maximum
}
private func oracleRefuses(_ metric: JSONResourceMetric,_ body: () throws -> Void) throws {
    do { try body(); Issue.record("Expected resource refusal: \(metric)") }
    catch let failure as JSONFailure {
        #expect(failure.category == .resource && failure.resource?.metric == metric)
    }
}

@Test func d02DetailedDeepRecursionAndMaterializedDepthAreIndependent() throws {
    let depth = 24
    let input = try JSONParser().parse(String(repeating: "{\"next\":",count: depth) + "null" + String(repeating: "}",count: depth))
    let unary = try oraclePlan(##"{"$id":"https://e.test/deep","type":"object","properties":{"next":{"$ref":"#"}}}"##)
    let branching = try oraclePlan(##"{"$id":"https://e.test/deep","type":"object","required":["mark"],"properties":{"next":{"$ref":"#"}}}"##)
    var limits = JSONLimits.offline
    let frames = UInt64(2*depth+1)
    limits[.evaluationFrames] = frames
    let validator = JSONSchemaValidator(options: .init(limits: limits))
    let terminal = witness(String(repeating: "/properties/next/$ref",count: depth) + "/type",
        String(repeating: "/next",count: depth),.string("type"),absolute: "https://e.test/deep#/type")
    let one = try validator.validateDetailed(input,against: unary)
    #expect(!one.isValid && one.diagnosticsComplete)
    let oneOutput = try one.output(limits: .offline)
    #expect(oracleContainerDepth(oneOutput) == 3)
    #expect(try oracleWitnesses(oneOutput,valid: false) == [terminal])

    let many = try validator.validateDetailed(input,against: branching)
    #expect(!many.isValid && many.diagnosticsComplete)
    let report = try many.outputWithReport(limits: .offline)
    let expected = (0..<depth).map { level in
        witness(String(repeating: "/properties/next/$ref",count: level) + "/required",
            String(repeating: "/next",count: level),.string("required"),absolute: "https://e.test/deep#/required")
    } + [terminal]
    #expect(try oracleWitnesses(report.result,valid: false) == expected)
    let materializedDepth = oracleContainerDepth(report.result)
    #expect(materializedDepth == UInt64(2*depth+1))
    var outputLimits = JSONLimits.offline
    outputLimits[.maxDepth] = materializedDepth
    #expect(try many.output(limits: outputLimits) == report.result)
    outputLimits[.maxDepth] -= 1
    try oracleRefuses(.maxDepth) { _ = try many.output(limits: outputLimits) }
    limits[.evaluationFrames] -= 1
    try oracleRefuses(.evaluationFrames) {
        _ = try JSONSchemaValidator(options: .init(limits: limits)).validateDetailed(input,against: unary)
    }
    #expect(try validator.validateDetailed(input,against: unary).output(limits: .offline) == oneOutput)
}
