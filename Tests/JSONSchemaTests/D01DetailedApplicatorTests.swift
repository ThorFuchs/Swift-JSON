// SPDX-License-Identifier: Apache-2.0
import JSON
@testable import JSONSchema
import Testing

private func capturePlan(_ schema: String, registry: JSONSchemaRegistry = .empty) throws -> CompiledJSONSchema {
    try JSONSchemaCompiler().compile(JSONSchemaDocument(JSONParser().parse(schema)), registry: registry)
}
private func capture(_ schema: String, _ instance: String, annotations: Bool = false,
                     limits: JSONLimits = .balanced, policy: JSONValidationDiagnosticPolicy = .complete) throws -> JSONOperationReport<JSONDetailedFragment> {
    let plan = try capturePlan(schema)
    let value = try JSONParser().parse(instance)
    let validator = JSONSchemaValidator(options: .init(limits: limits, output: .flag, diagnosticPolicy: policy, collectAnnotations: annotations))
    let detailed = try validator.validateDetailedCaptureWithReport(value, against: plan)
    // These are independent verdict witnesses, not the source of the tree.
    let flag = try JSONSchemaValidator(options: .init(output: .flag)).validate(value, against: plan)
    #expect(detailed.result.isValid == flag.isValid)
    return detailed
}
private func structure(_ fragment: JSONDetailedFragment) -> [String] {
    fragment.units.map { unit in
        "\(unit.valid ? "+" : "-") \(unit.keywordLocation.string) @\(unit.instanceLocation.string) \(unit.children)"
    }
}
private func errors(_ fragment: JSONDetailedFragment) -> [String] {
    fragment.units.compactMap { unit in unit.errorKeyword.map { _ in unit.keywordLocation.string + "@" + unit.instanceLocation.string } }
}
private func requireResource(_ metric: JSONResourceMetric, _ body: () throws -> Void) throws {
    do { try body(); Issue.record("expected resource refusal: \(metric)") }
    catch let failure as JSONFailure { #expect(failure.resource?.metric == metric) }
}

@Test func d01DetailedCompositionOwnsOnlyRelevantBranches() throws {
    let invalid = try capture(#"{"anyOf":[{"type":"string"},{"type":"number"}]}"#, "false").result
    #expect(!invalid.isValid && invalid.diagnosticsComplete)
    #expect(structure(invalid) == ["-  @ [1]", "- /anyOf @ [2, 4]", "- /anyOf/0 @ [3]", "- /anyOf/0/type @ []", "- /anyOf/1 @ [5]", "- /anyOf/1/type @ []"])
    #expect(errors(invalid) == ["/anyOf/0/type@", "/anyOf/1/type@"])
    let success = try capture(#"{"anyOf":[{"type":"number","title":"losing"},{"type":"string","title":"first"},{"minLength":1,"title":"second"}]}"#, #""x""#, annotations: true).result
    #expect(success.isValid && success.diagnosticsComplete && errors(success).isEmpty)
    #expect(success.units.compactMap(\.annotationValue) == [.string("first"), .string("second")])
    #expect(structure(success) == ["+  @ [1]", "+ /anyOf @ [2, 4]", "+ /anyOf/1 @ [3]", "+ /anyOf/1/title @ []", "+ /anyOf/2 @ [5]", "+ /anyOf/2/title @ []"])
    let zero = try capture(#"{"oneOf":[false,false]}"#, "null").result
    #expect(errors(zero) == ["/oneOf/0@", "/oneOf/1@"])
    let multiple = try capture(#"{"oneOf":[{"title":"first"},{"title":"second"},false]}"#, "null", annotations: true).result
    #expect(!multiple.isValid && multiple.diagnosticsComplete)
    #expect(errors(multiple) == ["/oneOf@"] && multiple.units.compactMap(\.annotationValue).isEmpty)
    let exactlyOne = try capture(#"{"oneOf":[false,{"title":"only"}]}"#, "null", annotations: true).result
    #expect(exactlyOne.isValid && exactlyOne.units.compactMap(\.annotationValue) == [.string("only")])
    let all = try capture(#"{"allOf":[{"title":"good"},false,{"type":"number"}]}"#, "null", annotations: true).result
    #expect(errors(all) == ["/allOf/1@", "/allOf/2/type@"] && all.units.compactMap(\.annotationValue).isEmpty)
}

@Test func d01DetailedContainsCountsAndConditionDisposition() throws {
    let minimum = try capture(#"{"contains":{"type":"number","title":"match"},"minContains":2}"#, #"[1,"bad",false]"#, annotations: true).result
    #expect(!minimum.isValid && minimum.diagnosticsComplete)
    #expect(errors(minimum) == ["/contains@", "/contains/type@/1", "/contains/type@/2"])
    #expect(minimum.units[1].children.count == 2 && minimum.units.compactMap(\.annotationValue).isEmpty)
    let maximum = try capture(#"{"contains":{"type":"number","title":"match"},"maxContains":1}"#, #"[1,"bad",2]"#, annotations: true).result
    #expect(errors(maximum) == ["/contains@"] && maximum.units.count == 2)
    let valid = try capture(#"{"contains":{"type":"number","title":"match"},"minContains":1}"#, #"[1,"bad"]"#, annotations: true).result
    #expect(valid.isValid && errors(valid).isEmpty)
    #expect(valid.units.first { $0.keywordLocation.string == "/contains" }?.annotationValue == .array([0]))
    #expect(valid.units.first { $0.keywordLocation.string == "/contains/title" }?.instanceLocation.string == "/0")
    let empty = try capture(#"{"contains":false,"minContains":1}"#, "[]").result
    #expect(errors(empty) == ["/contains@"])
    let condition = #"{"if":{"type":"number","title":"condition"},"then":{"minimum":10},"else":{"type":"string"}}"#
    #expect(errors(try capture(condition, "3", annotations: true).result) == ["/then/minimum@"])
    #expect(errors(try capture(condition, "false", annotations: true).result) == ["/else/type@"])
    let conditionSuccess = try capture(condition, "12", annotations: true).result
    #expect(conditionSuccess.isValid && conditionSuccess.units.compactMap(\.annotationValue) == [.string("condition")])
    #expect(errors(try capture(#"{"not":{"title":"discard"}}"#, "null", annotations: true).result) == ["/not@"])
    let negation = try capture(#"{"not":false}"#, "null", annotations: true).result
    #expect(negation.isValid && negation.units.count == 1)
}

@Test func d01DetailedObjectApplicationsAndUnevaluatedAuthority() throws {
    let raw = #"{"properties":{"a":{"type":"number"}},"patternProperties":{"^a":{"type":"string"},"a$":{"const":2}},"additionalProperties":false,"propertyNames":{"pattern":"^a"},"dependentSchemas":{"a":{"required":["absent"]},"missing":false}}"#
    let result = try capture(raw, #"{"a":false,"z":null}"#).result
    #expect(!result.isValid && result.diagnosticsComplete)
    #expect(errors(result) == ["/properties/a/type@/a", "/patternProperties/^a/type@/a", "/patternProperties/a$/const@/a", "/additionalProperties@/z", "/propertyNames/pattern@/z", "/dependentSchemas/a/required@"])
    #expect(result.units.filter { $0.keywordLocation.string == "/patternProperties" }.count == 1)
    let unevaluated = #"{"anyOf":[{"properties":{"a":true},"required":["a"]},{"properties":{"b":true},"required":["b"]}],"unevaluatedProperties":false}"#
    let passing = try capture(unevaluated, #"{"a":1,"b":2}"#, annotations: true).result
    #expect(passing.isValid && errors(passing).isEmpty)
    let failing = try capture(unevaluated, #"{"a":1,"b":2,"c":3}"#, annotations: true).result
    #expect(errors(failing) == ["/unevaluatedProperties@/c"] && failing.units.compactMap(\.annotationValue).isEmpty)
    let array = try capture(#"{"prefixItems":[{"type":"number"}],"items":{"type":"string"}}"#, #"[false,1,2]"#).result
    #expect(errors(array) == ["/prefixItems/0/type@/0", "/items/type@/1", "/items/type@/2"])
    let remaining = try capture(#"{"contains":{"type":"number"},"unevaluatedItems":false}"#, #"[1,"bad",3]"#).result
    #expect(errors(remaining) == ["/unevaluatedItems@/1"])
}

@Test func d01DetailedRepeatedReferencesAndDynamicTargetLocations() throws {
    let repeated = try capture(##"{"$id":"https://e.test/root","$defs":{"x":{"type":"number"}},"properties":{"a":{"$ref":"#/$defs/x"},"b":{"$ref":"#/$defs/x"}}}"##, #"{"a":false,"b":null}"#).result
    let leaves = repeated.units.filter { $0.errorKeyword != nil }
    #expect(leaves.map { $0.keywordLocation.string } == ["/properties/a/$ref/type", "/properties/b/$ref/type"])
    #expect(leaves.map { $0.instanceLocation.string } == ["/a", "/b"])
    #expect(leaves.allSatisfy { $0.absoluteKeywordLocation.string == "https://e.test/root#/$defs/x/type" })
    let base = try JSONSchemaDocument(JSONParser().parse(##"{"$id":"https://e.test/base","$dynamicAnchor":"node","type":"object","properties":{"next":{"$dynamicRef":"#node"}}}"##), retrievalURI: JSONSchemaURI("https://e.test/base"))
    let registry = try JSONSchemaRegistry(documents: [base])
    let plan = try capturePlan(##"{"$id":"https://e.test/override","$dynamicAnchor":"node","$ref":"https://e.test/base","required":["tag"]}"##, registry: registry)
    let root = try JSONParser().parse(#"{"tag":1,"next":{}}"#)
    let result = try JSONSchemaValidator().validateDetailedCaptureWithReport(root, against: plan).result
    #expect(!result.isValid)
    let dynamic = try #require(result.units.first { $0.errorKeyword == JSONKey("required") })
    #expect(dynamic.instanceLocation.string == "/next")
    #expect(dynamic.keywordLocation.string == "/$ref/properties/next/$dynamicRef/required")
    #expect(dynamic.absoluteKeywordLocation.string == "https://e.test/override#/required")
    #expect(!result.units.contains { $0.errorKeyword != nil && $0.absoluteKeywordLocation.string == "https://e.test/base#/required" })
}

@Test func d01DetailedFragmentOmissionsFollowRelevantPolarityAndQuotas() throws {
    var limits = JSONLimits.balanced; limits[.issues] = 0
    let passing = try capture(#"{"anyOf":[false,true]}"#, "null", limits: limits, policy: .bestEffort).result
    #expect(passing.isValid && passing.diagnosticsComplete && passing.units.count == 1)
    let failing = try capture(#"{"anyOf":[false,false]}"#, "null", limits: limits, policy: .bestEffort).result
    #expect(!failing.isValid && !failing.diagnosticsComplete && failing.units.count == 1)
    let schema = #"{"anyOf":[{"type":"number"},{"type":"string"}]}"#
    let complete = try capture(schema, "false")
    for metric in [JSONResourceMetric.diagnosticBytes, .issues, .workUnits, .evaluationWorkUnits, .retainedBytes] {
        var exact = JSONLimits.balanced
        exact[metric] = metric == .retainedBytes ? complete.statistics.peakLogicalRetainedBytes : complete.statistics[metric]
        #expect(try capture(schema, "false", limits: exact).statistics == complete.statistics)
        exact[metric] -= 1
        try requireResource(metric) { _ = try capture(schema, "false", limits: exact) }
    }
    limits = .balanced; limits[.diagnosticBytes] = complete.statistics[.diagnosticBytes] - 1
    let missingWrapper = try capture(schema, "false", limits: limits, policy: .bestEffort).result
    #expect(!missingWrapper.isValid && !missingWrapper.diagnosticsComplete && missingWrapper.units.count == 1)
    limits = .balanced; limits[.issues] = 1
    let partial = try capture(schema, "false", limits: limits, policy: .bestEffort).result
    #expect(!partial.isValid && !partial.diagnosticsComplete && errors(partial) == ["/anyOf/0/type@"])
    #expect(partial.units.first { $0.keywordLocation.string == "/anyOf" }?.diagnosticsComplete == false)
    limits = .balanced; limits[.annotationEntries] = 0
    try requireResource(.annotationEntries) { _ = try capture(#"{"title":"value"}"#, "null", annotations: true, limits: limits, policy: .bestEffort) }
    limits = .balanced; limits[.diagnosticBytes] = 0
    let omittedAnnotation = try capture(#"{"title":"value"}"#, "null", annotations: true, limits: limits, policy: .bestEffort).result
    #expect(omittedAnnotation.isValid && !omittedAnnotation.diagnosticsComplete && omittedAnnotation.units.count == 1)
}

@Test func d01DetailedOperationalErrorsRemainTerminalAndPlanReuseIsIndependent() async throws {
    let plan = try capturePlan(#"{"anyOf":[true,{"pattern":"^(a+)+$"}]}"#)
    var limits = JSONLimits.balanced; limits[.regexSearchWorkUnits] = 2000
    let restricted = JSONSchemaValidator(options: .init(limits: limits, diagnosticPolicy: .bestEffort))
    try requireResource(.regexSearchWorkUnits) {
        _ = try restricted.validateDetailedCaptureWithReport(.string(String(repeating: "a", count: 100) + "!"), against: plan)
    }
    let cycle = try capturePlan(##"{"anyOf":[true,{"$ref":"#"}]}"##)
    do { _ = try restricted.validateDetailedCaptureWithReport(.null, against: cycle); Issue.record("cycle became a verdict") }
    catch let failure as JSONSchemaEvaluationFailure { #expect(failure.category == .nonproductiveReference) }
    let reusable = try capturePlan(#"{"properties":{"a":{"anyOf":[{"type":"number","title":"number"},{"type":"string","title":"string"}]}},"required":["a"]}"#)
    let validator = JSONSchemaValidator(options: .init(collectAnnotations: true))
    let input = try JSONParser().parse(#"{"a":1}"#)
    let reference = try validator.validateDetailedCaptureWithReport(input, against: reusable)
    let cancelled = Task.detached {
        withUnsafeCurrentTask { $0?.cancel() }
        return try validator.validateDetailedCaptureWithReport(input, against: reusable)
    }
    await #expect(throws: CancellationError.self) { _ = try await cancelled.value }
    try await withThrowingTaskGroup(of: Bool.self) { group in
        for i in 0..<8 {
            group.addTask {
                let value = i % 2 == 0 ? input : .null
                let result = try validator.validateDetailedCaptureWithReport(value, against: reusable)
                if i % 2 == 0 { return result.statistics == reference.statistics && structure(result.result) == structure(reference.result) }
                return result.result.isValid && result.result.units.count == 1
            }
        }
        for try await valid in group { #expect(valid) }
    }
}

@Test func d01DetailedArenaRetiresDiscardedPayloadAndEdgesButKeepsAdmission() throws {
    var meter = try JSONWorkMeter(limits: .balanced, domain: .schemaEvaluation)
    let location = (try JSONPointer(parsing: ""), try JSONPointer(parsing: ""), try JSONSchemaURI("https://e.test/root#"))
    let arena = JSONDetailedArena()
    try meter.retain(10)
    let root = try arena.add(location, payloadBytes: 10, meter: &meter)
    try meter.retain(20)
    let losing = try arena.add(location, payloadBytes: 20, valid: false, meter: &meter)
    try meter.charge(.issues); try meter.charge(.diagnosticBytes, 50)
    try arena.error("type", at: losing, bytes: 0, meter: &meter)
    try arena.append(losing, to: root, meter: &meter)
    try meter.retain(30); try meter.charge(.annotationBytes, 30); try meter.charge(.annotationEntries)
    let winning = try arena.add(location, payloadBytes: 0, meter: &meter)
    try arena.annotation(.string("kept"), at: winning, bytes: 30, annotationBytes: 30, meter: &meter)
    try arena.append(winning, to: root, meter: &meter)
    let before = meter.used(.retainedBytes)
    #expect(before == 3 * JSONDetailedArena.slotBytes + 2 * JSONDetailedArena.edgeBytes + 60)
    try arena.select(root, keeping: true, meter: &meter)
    #expect(meter.used(.retainedBytes) == before - 20 - JSONDetailedArena.edgeBytes)
    #expect(meter.used(.issues) == 1 && meter.used(.diagnosticBytes) == 50)
    let result = try arena.transfer(meter: &meter)
    #expect(result.units.count == 2 && result.units[0].children == [1])
    #expect(result.units[1].annotationValue == .string("kept"))
    #expect(meter.used(.retainedBytes) == 2 * JSONDetailedArena.unitBytes + JSONDetailedArena.edgeBytes + 40)
    #expect(meter.used(.annotationBytes) == 30 && meter.used(.annotationEntries) == 1)
    #expect(meter.used(.issues) == 1 && meter.used(.diagnosticBytes) == 50)
}
