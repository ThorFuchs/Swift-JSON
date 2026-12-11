// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONSchema
import Testing

private func dxbSchemaResource<T>(_ body: () throws -> T) throws -> JSONFailure? {
    do { _ = try body(); return nil }
    catch let failure as JSONFailure { return failure }
}
private func dxbCompileFailure<T>(_ body: () throws -> T) throws -> JSONSchemaCompilationFailure? {
    do { _ = try body(); return nil }
    catch let failure as JSONSchemaCompilationFailure { return failure }
}

@Test func dxbRawCompilerPreservesLegacyReferenceAndOfflineRegistry() throws {
    let compiler = JSONSchemaCompiler()
    let old: (JSONSchemaDocument, JSONSchemaRegistry) throws -> CompiledJSONSchema = compiler.compile
    let uri = try JSONSchemaURI("https://example.invalid/root")
    let target = try JSONSchemaURI("https://example.invalid/target")
    let resource = try JSONSchemaDocument(JSON.parse(#"{"type":"integer"}"#), retrievalURI: target)
    let registry = try JSONSchemaRegistry(documents: [resource])
    let raw = try JSON.parse(#"{"$ref":"https://example.invalid/target"}"#)
    let plan = try compiler.compileRaw(raw, retrievalURI: uri, registry: registry)
    let report = try compiler.compileWithReport(raw, retrievalURI: uri, registry: registry)
    let prior = try old(JSONSchemaDocument(raw, retrievalURI: uri), registry)
    #expect(plan.document.raw == raw && plan.document.retrievalURI == uri)
    for input: JSON in [1, .null, "x"] {
        let actual = try plan.validateWithReport(input)
        let expected = try JSONSchemaValidator().validateWithReport(input, against: report.result)
        #expect(actual.statistics == expected.statistics)
        #expect(try actual.result.output() == expected.result.output())
        #expect(try prior.validate(input).isValid == actual.result.isValid)
    }
    #expect(try compiler.compileRaw(true).validate(.null).isValid)
    #expect(try !compiler.compileRaw(false, retrievalURI: nil).validate(.null).isValid)
    for bad in [JSON.null, try JSON.parse(#"{"type":7}"#)] {
        let failure = try dxbCompileFailure { try compiler.compileWithReport(bad) }
        #expect(failure != nil)
        #expect(try dxbCompileFailure { try compiler.compileRaw(bad) } == failure)
    }
}

@Test func dxbRawCompilerDoesNotResetCompilationBudget() throws {
    let raw = try JSON.parse(#"{"type":"object","properties":{"a":{"type":"integer"}},"required":["a"]}"#)
    let base = try JSONSchemaCompiler().compileWithReport(raw)
    let instance = try JSON.parse(#"{"a":1}"#)
    for (metric, amount) in [(JSONResourceMetric.workUnits, base.statistics[.workUnits]),
                             (.compileWorkUnits, base.statistics[.compileWorkUnits]),
                             (.retainedBytes, base.statistics.peakLogicalRetainedBytes)] {
        #expect(amount > 0)
        var limits = JSONLimits.balanced; limits[metric] = amount
        let exact = JSONSchemaCompiler(options: .init(limits: limits))
        #expect(try exact.compileRaw(raw).validate(instance).isValid)
        limits[metric] -= 1
        let short = JSONSchemaCompiler(options: .init(limits: limits))
        let failure = try dxbSchemaResource { try short.compileWithReport(raw) }
        #expect(failure?.resource?.metric == metric)
        #expect(try dxbSchemaResource { try short.compileRaw(raw) } == failure)
    }
}

@Test func dxbPlanReportsPreserveLegacyAndDetailedPolicies() throws {
    let plan = try JSONSchemaCompiler().compileRaw(JSON.parse(#"{"type":"string","minLength":2,"format":"email","title":"address"}"#))
    for options in [JSONSchemaOptions(), .init(output: .flag), .init(formatAssertion: true), .init(collectAnnotations: true)] {
        let validator = JSONSchemaValidator(options: options)
        for input: JSON in ["a", "a@b.example", 42] {
            let old = try validator.validateWithReport(input, against: plan)
            let new = try plan.validateWithReport(input, options: options)
            #expect(old.statistics == new.statistics)
            #expect(old.result.outputStyle == new.result.outputStyle)
            #expect(old.result.diagnosticsComplete == new.result.diagnosticsComplete)
            #expect(try old.result.output() == new.result.output())
            let expected = try validator.validateDetailedWithReport(input, against: plan)
            let actual = try plan.validateDetailedWithReport(input, options: options)
            #expect(expected.statistics == actual.statistics)
            #expect(expected.result.isValid == actual.result.isValid)
            #expect(expected.result.diagnosticsComplete == actual.result.diagnosticsComplete)
            #expect(try expected.result.output() == actual.result.output())
            #expect(try plan.validateDetailed(input, options: options).output() == actual.result.output())
        }
    }
}

@Test func dxbPlanReportBoundariesAndBestEffortRemainExplicit() throws {
    let plan = try JSONSchemaCompiler().compileRaw(JSON.parse(#"{"type":"object","required":["a","b"]}"#))
    let input = try JSON.parse("{}")
    let legacy = try plan.validateWithReport(input)
    let detailed = try plan.validateDetailedWithReport(input)
    #expect(!legacy.result.isValid && !detailed.result.isValid)
    for (metric, amount) in [(JSONResourceMetric.workUnits, detailed.statistics[.workUnits]),
                             (.evaluationWorkUnits, detailed.statistics[.evaluationWorkUnits]),
                             (.retainedBytes, detailed.statistics.peakLogicalRetainedBytes)] {
        #expect(amount > 0)
        var limits = JSONLimits.balanced; limits[metric] = amount
        #expect(try plan.validateDetailedWithReport(input, options: .init(limits: limits)).statistics == detailed.statistics)
        limits[metric] -= 1
        let options = JSONSchemaOptions(limits: limits)
        let failure = try dxbSchemaResource { try JSONSchemaValidator(options: options).validateDetailedWithReport(input, against: plan) }
        #expect(failure?.resource?.metric == metric)
        #expect(try dxbSchemaResource { try plan.validateDetailedWithReport(input, options: options) } == failure)
        #expect(try dxbSchemaResource { try plan.validateDetailed(input, options: options) } == failure)
    }
    var limits = JSONLimits.balanced; limits[.workUnits] = legacy.statistics[.workUnits]
    #expect(try plan.validateWithReport(input, options: .init(limits: limits)).statistics == legacy.statistics)
    limits[.workUnits] -= 1
    let short = JSONSchemaOptions(limits: limits)
    let failure = try dxbSchemaResource { try JSONSchemaValidator(options: short).validateWithReport(input, against: plan) }
    #expect(failure?.resource?.metric == .workUnits)
    #expect(try dxbSchemaResource { try plan.validateWithReport(input, options: short) } == failure)
    limits = .balanced; limits[.issues] = 0
    let best = JSONSchemaOptions(limits: limits, diagnosticPolicy: .bestEffort)
    let basic = try plan.validateWithReport(input, options: best)
    let captured = try plan.validateDetailedWithReport(input, options: best)
    #expect(!basic.result.isValid && !basic.result.diagnosticsComplete)
    #expect(!captured.result.isValid && !captured.result.diagnosticsComplete)
    #expect(throws: JSONFailure.self) { try plan.validateDetailedWithReport(input, options: .init(limits: limits)) }
}

@Test func dxbSharedSchemaPlanCancellationAndIndependentReports() async throws {
    let compiler = JSONSchemaCompiler()
    let raw = try JSON.parse(#"{"type":"string","pattern":"^a+$"}"#)
    let plan = try compiler.compileRaw(raw)
    let expected = try plan.validateDetailedWithReport("aaa")
    let cancelled = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        #expect(throws: CancellationError.self) { try compiler.compileRaw(raw) }
        #expect(throws: CancellationError.self) { try plan.validateWithReport("aaa") }
        #expect(throws: CancellationError.self) { try plan.validateDetailed("aaa") }
        #expect(throws: CancellationError.self) { try plan.validateDetailedWithReport("aaa") }
    }
    await cancelled.value
    try await withThrowingTaskGroup(of: Bool.self) { group in
        for _ in 0..<4 {
            group.addTask {
                let actual = try plan.validateDetailedWithReport("aaa")
                return actual.result.isValid && actual.statistics == expected.statistics
            }
        }
        for try await same in group { #expect(same) }
    }
}
