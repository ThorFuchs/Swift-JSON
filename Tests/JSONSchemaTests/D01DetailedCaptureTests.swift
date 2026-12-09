// SPDX-License-Identifier: Apache-2.0
import JSON
@testable import JSONSchema
import Testing

private func d01Plan(_ text: String) throws -> CompiledJSONSchema {
    try JSONSchemaCompiler().compileWithReport(JSONParser().parse(text)).result
}

private func d01Resource(_ metric: JSONResourceMetric, _ body: () throws -> Void) throws {
    do { try body(); Issue.record("expected resource refusal: \(metric)") }
    catch let failure as JSONFailure { #expect(failure.resource?.metric == metric) }
}

@Test func d01DetailedLeafCapturesActualAssertionCoordinatesAndBooleanRoot() throws {
    let validator = JSONSchemaValidator(options: .init(formatAssertion: true, output: .flag))
    let plan = try d01Plan(#"{"$id":"https://e.test/leaf","type":"number","const":5,"pattern":"^a$","format":"email"}"#)
    let invalid = try validator.validateDetailedLeafWithReport(.string("bad"), against: plan)
    let fragment = invalid.result
    #expect(!fragment.isValid && fragment.diagnosticsComplete)
    #expect(fragment.units.count == 5 && fragment.units[0].children == [1,2,3,4])
    #expect(fragment.units[0].keywordLocation.string.isEmpty && fragment.units[0].instanceLocation.string.isEmpty)
    #expect(fragment.units[0].absoluteKeywordLocation.string == "https://e.test/leaf#")
    #expect(fragment.units[0].errorKeyword == nil)
    for (unit, keyword) in zip(fragment.units.dropFirst(), ["type", "const", "pattern", "format"]) {
        #expect(!unit.valid && unit.children.isEmpty && unit.errorKeyword == JSONKey(keyword))
        #expect(unit.instanceLocation.string.isEmpty && unit.keywordLocation.string == "/" + keyword)
        #expect(unit.absoluteKeywordLocation.string == "https://e.test/leaf#/" + keyword)
    }
    #expect(invalid.statistics[.nodes] == 1 && invalid.statistics[.issues] == 4)
    let boolean = try validator.validateDetailedLeafWithReport(.null, against: d01Plan("false"))
    #expect(!boolean.result.isValid && boolean.result.diagnosticsComplete && boolean.result.units.count == 1)
    #expect(boolean.result.units[0].errorKeyword == JSONKey("") && boolean.result.units[0].children.isEmpty)
    #expect(boolean.result.units[0].absoluteKeywordLocation.string == "urn:swift-json:root#")
    #expect(boolean.statistics[.issues] == 1)
    let valid = try validator.validateDetailedLeafWithReport(.null, against: d01Plan("true"))
    #expect(valid.result.isValid && valid.result.diagnosticsComplete && valid.result.units.count == 1)
    #expect(valid.result.units[0].errorKeyword == nil && valid.statistics[.issues] == 0)
    let numeric = try validator.validateDetailedLeafWithReport(.number(5), against: plan)
    #expect(numeric.result.isValid && numeric.result.units.count == 1)
}

@Test func d01DetailedLeafFiniteQuotasAndBestEffortAreDistinct() throws {
    let plan = try d01Plan(#"{"type":"number","const":5}"#)
    let instance = JSON.null
    let complete = try JSONSchemaValidator().validateDetailedLeafWithReport(instance, against: plan)
    #expect(!complete.result.isValid && complete.result.units.count == 3 && complete.result.diagnosticsComplete)
    let metrics: [JSONResourceMetric] = [.issues, .diagnosticBytes, .workUnits, .evaluationWorkUnits]
    var limits = JSONLimits.balanced
    for metric in metrics { limits[metric] = complete.statistics[metric] }
    limits[.retainedBytes] = complete.statistics.peakLogicalRetainedBytes
    let exact = try JSONSchemaValidator(options: .init(limits: limits)).validateDetailedLeafWithReport(instance, against: plan)
    #expect(exact.statistics == complete.statistics)
    for metric in metrics + [.retainedBytes] {
        var less = limits; less[metric] -= 1
        try d01Resource(metric) { _ = try JSONSchemaValidator(options: .init(limits: less)).validateDetailedLeafWithReport(instance, against: plan) }
    }
    for metric in [JSONResourceMetric.issues, .diagnosticBytes] {
        var zero = JSONLimits.balanced; zero[metric] = 0
        let result = try JSONSchemaValidator(options: .init(limits: zero, diagnosticPolicy: .bestEffort)).validateDetailedLeafWithReport(instance, against: plan)
        #expect(!result.result.isValid && !result.result.diagnosticsComplete && result.result.units.count == 1)
        #expect(result.result.units[0].children.isEmpty && result.statistics[.issues] == 0)
        let boolean = try JSONSchemaValidator(options: .init(limits: zero, diagnosticPolicy: .bestEffort)).validateDetailedLeafWithReport(instance, against: d01Plan("false"))
        #expect(!boolean.result.isValid && !boolean.result.diagnosticsComplete && boolean.result.units[0].errorKeyword == nil)
    }
    var one = JSONLimits.balanced; one[.issues] = 1
    let partial = try JSONSchemaValidator(options: .init(limits: one, diagnosticPolicy: .bestEffort)).validateDetailedLeafWithReport(instance, against: plan)
    #expect(!partial.result.isValid && !partial.result.diagnosticsComplete && partial.result.units.count == 2)
    #expect(partial.result.units[0].children == [1] && partial.result.units[1].errorKeyword == JSONKey("type"))
    // Best-effort does not recover terminal owned-work/retention failure.
    var bounded = JSONLimits.balanced; bounded[.retainedBytes] = 0
    try d01Resource(.retainedBytes) { _ = try JSONSchemaValidator(options: .init(limits: bounded, diagnosticPolicy: .bestEffort)).validateDetailedLeafWithReport(instance, against: plan) }
}

@Test func d01DetailedLeafRefusesUnbuiltScopesAndKeepsLegacyAuthority() throws {
    for text in [#"{"allOf":[false]}"#, #"{"properties":{"a":false}}"#, ##"{"$defs":{"x":false},"$ref":"#/$defs/x"}"##] {
        let plan = try d01Plan(text)
        do { _ = try JSONSchemaValidator().validateDetailedLeafWithReport(.null, against: plan); Issue.record("incomplete stage returned as complete") }
        catch let failure as JSONSchemaEvaluationFailure { #expect(failure.category == .outputUnavailable) }
        _ = try JSONSchemaValidator().validate(.null, against: plan)
    }
    let plan = try d01Plan(#"{"title":"not captured yet"}"#)
    do { _ = try JSONSchemaValidator(options: .init(collectAnnotations: true)).validateDetailedLeafWithReport(.null, against: plan); Issue.record("annotation scope admitted early") }
    catch let failure as JSONSchemaEvaluationFailure { #expect(failure.category == .outputUnavailable) }
    let flag = try JSONSchemaValidator(options: .init(output: .flag, collectAnnotations: true)).validate(.null, against: plan)
    #expect(flag.isValid && flag.annotations.count == 1)
}

@Test func d01DetailedLeafCancellationAndConcurrentReuse() async throws {
    let plan = try d01Plan(#"{"type":"number","const":5}"#)
    let validator = JSONSchemaValidator()
    let reference = try validator.validateDetailedLeafWithReport(.null, against: plan)
    let cancelled = Task.detached {
        withUnsafeCurrentTask { $0?.cancel() }
        return try validator.validateDetailedLeafWithReport(.null, against: plan)
    }
    await #expect(throws: CancellationError.self) { _ = try await cancelled.value }
    try await withThrowingTaskGroup(of: Bool.self) { group in
        for i in 0..<8 {
            group.addTask {
                let report = try validator.validateDetailedLeafWithReport(i % 2 == 0 ? .null : .number(5), against: plan)
                if i % 2 == 0 { return !report.result.isValid && report.statistics == reference.statistics && report.result.units.count == 3 }
                return report.result.isValid && report.result.units.count == 1
            }
        }
        for try await valid in group { #expect(valid) }
    }
}

private func d01Reachable(_ fragment: JSONDetailedFragment) -> [JSONDetailedFragment.Unit] {
    var pending = [0], result: [JSONDetailedFragment.Unit] = []
    while let index = pending.popLast() {
        let unit = fragment.units[index]
        #expect(!unit.retired)
        result.append(unit)
        pending.append(contentsOf: unit.children.reversed())
    }
    return result
}

@Test func d01DetailedApplicationBranchDispositions() throws {
    let cases: [(String,String,Bool,[String])] = [
        (#"{"allOf":[{"type":"number"},{"const":5}]}"#, "null", false, ["/allOf/0/type","/allOf/1/const"]),
        (#"{"anyOf":[{"type":"number"},{"const":5}]}"#, "null", false, ["/anyOf/0/type","/anyOf/1/const"]),
        (#"{"anyOf":[false,true]}"#, "null", true, []),
        (#"{"oneOf":[false,true,true]}"#, "null", false, ["/oneOf"]),
        (#"{"oneOf":[false,false]}"#, "null", false, ["/oneOf/0","/oneOf/1"]),
        (#"{"oneOf":[false,true]}"#, "null", true, []),
        (#"{"not":false}"#, "null", true, []),
        (#"{"not":true}"#, "null", false, ["/not"]),
        (#"{"if":false,"then":false,"else":{"type":"number"}}"#, "null", false, ["/else/type"]),
        (#"{"if":true,"then":false,"else":false}"#, "null", false, ["/then"]),
        (#"{"contains":{"type":"number"},"minContains":2}"#, "[1,null]", false, ["/contains","/contains/type"]),
        (#"{"contains":{"type":"number"},"maxContains":1}"#, "[1,2,null]", false, ["/contains"]),
        (#"{"contains":{"type":"number"}}"#, "[1,null]", true, []),
        (#"{"contains":true}"#, "[]", false, ["/contains"])
    ]
    for (schema, input, valid, paths) in cases {
        let plan = try d01Plan(schema), instance = try JSONParser().parse(input)
        let validator = JSONSchemaValidator()
        let result = try validator.validateDetailedApplicationsWithReport(instance,against: plan).result
        #expect(result.isValid == valid && result.diagnosticsComplete)
        #expect(try validator.validate(instance,against: plan).isValid == result.isValid)
        let units = d01Reachable(result)
        #expect(units.filter { $0.errorKeyword != nil }.map { $0.keywordLocation.string } == paths)
    }
}

@Test func d01DetailedApplicationActualReferenceAndObjectCoordinates() throws {
    let plan = try d01Plan(##"{"$id":"https://e.test/root","$defs":{"target":{"type":"number"}},"properties":{"a":{"$ref":"#/$defs/target"},"b":{"$ref":"#/$defs/target"}},"patternProperties":{"^a":{"const":5}},"additionalProperties":false}"##)
    let input = try JSONParser().parse(#"{"a":null,"b":null,"c":0}"#)
    let result = try JSONSchemaValidator().validateDetailedApplicationsWithReport(input,against: plan).result
    let errors = d01Reachable(result).filter { $0.errorKeyword != nil }
    #expect(!result.isValid && result.diagnosticsComplete)
    #expect(errors.map { $0.instanceLocation.string } == ["/a","/b","/a","/c"])
    #expect(errors.map { $0.keywordLocation.string } == ["/properties/a/$ref/type","/properties/b/$ref/type","/patternProperties/^a/const","/additionalProperties"])
    #expect(errors[0].absoluteKeywordLocation.string == "https://e.test/root#/$defs/target/type")
    #expect(errors[0].absoluteKeywordLocation.string == errors[1].absoluteKeywordLocation.string)
    let nested = try d01Plan(#"{"prefixItems":[false],"items":{"type":"number"},"unevaluatedItems":false}"#)
    let nestedResult = try JSONSchemaValidator().validateDetailedApplicationsWithReport(JSONParser().parse("[0,null]"),against: nested).result
    #expect(!nestedResult.isValid && nestedResult.diagnosticsComplete)
    #expect(d01Reachable(nestedResult).filter { $0.errorKeyword != nil }.map { $0.instanceLocation.string }.contains("/1"))
}

@Test func d01DetailedApplicationDiscardedOmissionsAndStrictRefusal() throws {
    var limits = JSONLimits.balanced
    limits[.issues] = 0
    let best = JSONSchemaValidator(options: .init(limits: limits,diagnosticPolicy: .bestEffort))
    let discarded = try best.validateDetailedApplicationsWithReport(.null,against: d01Plan(#"{"anyOf":[false,true]}"#)).result
    #expect(discarded.isValid && discarded.diagnosticsComplete && d01Reachable(discarded).count == 1)
    let relevant = try best.validateDetailedApplicationsWithReport(.null,against: d01Plan(#"{"anyOf":[false,false]}"#)).result
    #expect(!relevant.isValid && !relevant.diagnosticsComplete && d01Reachable(relevant).count == 1)
    let strict = JSONSchemaValidator(options: .init(limits: limits))
    try d01Resource(.issues) { _ = try strict.validateDetailedApplicationsWithReport(.null,against: d01Plan(#"{"anyOf":[false,true]}"#)) }
    limits = .balanced
    limits[.diagnosticBytes] = 0
    let zero = JSONSchemaValidator(options: .init(limits: limits,diagnosticPolicy: .bestEffort))
    let omitted = try zero.validateDetailedApplicationsWithReport(.null,against: d01Plan(#"{"allOf":[false]}"#)).result
    #expect(!omitted.isValid && !omitted.diagnosticsComplete && d01Reachable(omitted).count == 1)
    do {
        _ = try JSONSchemaValidator(options: .init(collectAnnotations: true)).validateDetailedApplicationsWithReport(.null,against: d01Plan("true"))
        Issue.record("D01.2A unexpectedly admitted annotation scope")
    } catch let failure as JSONSchemaEvaluationFailure { #expect(failure.category == .outputUnavailable) }
}

@Test func d01DetailedAnnotationsSelectActualBranchPolarity() throws {
    let cases: [(String,String,Bool,[String])] = [
        (#"{"anyOf":[{"type":"number","title":"loser"},{"type":"string","title":"winner"},{"description":"second winner"}],"default":null}"#, #""x""#, true, ["/anyOf/1/title","/anyOf/2/description","/default"]),
        (#"{"oneOf":[{"title":"one"},{"title":"two"},false]}"#, "null", false, []),
        (#"{"oneOf":[false,{"title":"winner"}]}"#, "null", true, ["/oneOf/1/title"]),
        (#"{"allOf":[{"title":"ignored"},false]}"#, "null", false, []),
        (#"{"not":{"title":"ignored"}}"#, "null", false, []),
        (#"{"if":{"title":"condition"},"then":{"title":"then"},"else":{"title":"else"}}"#, "null", true, ["/if/title","/then/title"]),
        (#"{"if":false,"then":{"title":"then"},"else":{"title":"else"}}"#, "null", true, ["/else/title"]),
        (#"{"contains":{"type":"number","title":"match"}}"#, "[1,null]", true, ["/contains","/contains/title"]),
        (#"{"contains":{"type":"number","title":"match"},"minContains":2}"#, "[1,null]", false, [])
    ]
    let validator = JSONSchemaValidator(options: .init(collectAnnotations: true))
    for (schema,input,valid,paths) in cases {
        let plan = try d01Plan(schema), instance = try JSONParser().parse(input)
        let detailed = try validator.validateDetailedCaptureWithReport(instance,against: plan)
        let legacy = try validator.validateWithReport(instance,against: plan)
        let units = d01Reachable(detailed.result)
        #expect(detailed.result.isValid == valid && detailed.result.diagnosticsComplete)
        #expect(legacy.result.isValid == valid)
        #expect(units.allSatisfy { $0.valid == valid })
        #expect(units.filter { $0.annotation != nil }.map { $0.keywordLocation.string }.sorted() == paths.sorted())
        for unit in units where unit.annotation != nil {
            #expect(legacy.result.annotations.contains { $0.keywordLocation.string == unit.keywordLocation.string &&
                $0.instanceLocation.string == unit.instanceLocation.string &&
                $0.absoluteKeywordLocation?.string == unit.absoluteKeywordLocation.string && $0.value == unit.annotation })
        }
        #expect(detailed.statistics[.annotationEntries] == legacy.statistics[.annotationEntries])
        #expect(detailed.statistics[.annotationBytes] == legacy.statistics[.annotationBytes])
    }
}

@Test func d01DetailedAnnotationsRetainAggregatePayloadAndChildrenAtActualLocations() throws {
    let schema = ##"{"$id":"https://e.test/root","$defs":{"target":{"title":"reference"}},"properties":{"a":{"$ref":"#/$defs/target"}},"patternProperties":{"^a":{"unknown":{"x":1}}},"additionalProperties":true}"##
    let plan = try d01Plan(schema), input = try JSONParser().parse(#"{"a":1,"b":2}"#)
    let validator = JSONSchemaValidator(options: .init(collectAnnotations: true))
    let detailed = try validator.validateDetailedCaptureWithReport(input,against: plan).result
    let units = d01Reachable(detailed)
    let propertyGroup = try #require(units.first { $0.keywordLocation.string == "/properties" && $0.annotation != nil })
    #expect(propertyGroup.annotation == .array([.string("a")]))
    #expect(!propertyGroup.children.isEmpty)
    let referenced = try #require(units.first { $0.keywordLocation.string == "/properties/a/$ref/title" })
    #expect(referenced.annotation == .string("reference"))
    #expect(referenced.instanceLocation.string == "/a")
    #expect(referenced.absoluteKeywordLocation.string == "https://e.test/root#/$defs/target/title")
    let unknown = try #require(units.first { $0.keywordLocation.string == "/patternProperties/^a/unknown" })
    #expect(unknown.annotation == (try JSONParser().parse(#"{"x":1}"#)))
    let additional = try #require(units.first { $0.keywordLocation.string == "/additionalProperties" })
    #expect(additional.annotation == .array([.string("b")]))
    let legacy = try validator.validate(input,against: plan)
    #expect(units.filter { $0.annotation != nil }.count == legacy.annotations.count)
}

@Test func d01DetailedAnnotationsOmissionKeepsSemanticAnnotationQuotas() throws {
    let plan = try d01Plan(#"{"anyOf":[false,{"title":"retained"}]}"#)
    var limits = JSONLimits.balanced
    limits[.issues] = 0
    let best = JSONSchemaValidator(options: .init(limits: limits,diagnosticPolicy: .bestEffort,collectAnnotations: true))
    let selected = try best.validateDetailedCaptureWithReport(.null,against: plan).result
    #expect(selected.isValid && selected.diagnosticsComplete)
    #expect(d01Reachable(selected).contains { $0.annotation == .string("retained") })
    let simple = try d01Plan(#"{"title":"metadata","default":null}"#)
    limits = .balanced
    limits[.diagnosticBytes] = 0
    let omitted = JSONSchemaValidator(options: .init(limits: limits,diagnosticPolicy: .bestEffort,collectAnnotations: true))
    let partial = try omitted.validateDetailedCaptureWithReport(.null,against: simple)
    let legacy = try omitted.validateWithReport(.null,against: simple)
    #expect(partial.result.isValid && !partial.result.diagnosticsComplete)
    #expect(d01Reachable(partial.result).count == 1)
    #expect(partial.statistics[.annotationEntries] == legacy.statistics[.annotationEntries])
    #expect(partial.statistics[.annotationBytes] == legacy.statistics[.annotationBytes])
    for metric in [JSONResourceMetric.annotationEntries,.annotationBytes] {
        var zero = limits; zero[metric] = 0
        try d01Resource(metric) {
            _ = try JSONSchemaValidator(options: .init(limits: zero,diagnosticPolicy: .bestEffort,collectAnnotations: true)).validateDetailedCaptureWithReport(.null,against: simple)
        }
    }
    try d01Resource(.diagnosticBytes) {
        _ = try JSONSchemaValidator(options: .init(limits: limits,collectAnnotations: true)).validateDetailedCaptureWithReport(.null,against: simple)
    }
    let reference = try JSONSchemaValidator(options: .init(collectAnnotations: true)).validateDetailedCaptureWithReport(.null,against: d01Plan(#"{"allOf":[true,false]}"#))
    let long = String(repeating: "x",count: 2048)
    let irrelevant = try d01Plan("{\"allOf\":[{\"title\":\"" + long + "\"},false]}")
    var errorBudget = JSONLimits.balanced
    // A discarded speculative structural group may still consume its
    // cumulative diagnostic reservation. Allow that bounded cost while
    // keeping the large annotation inadmissible.
    #expect(reference.statistics[.diagnosticBytes] < 1024)
    errorBudget[.diagnosticBytes] = reference.statistics[.diagnosticBytes] + 1024
    let selectedError = try JSONSchemaValidator(options: .init(limits: errorBudget,diagnosticPolicy: .bestEffort,collectAnnotations: true)).validateDetailedCaptureWithReport(.null,against: irrelevant)
    #expect(!selectedError.result.isValid && selectedError.result.diagnosticsComplete)
    #expect(d01Reachable(selectedError.result).allSatisfy { $0.annotation == nil })
    #expect(d01Reachable(selectedError.result).contains { $0.errorKeyword != nil })
}
