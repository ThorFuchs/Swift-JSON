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
