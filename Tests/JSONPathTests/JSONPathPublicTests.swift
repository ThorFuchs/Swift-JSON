// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONPath
import Testing

@Test func pathPublicFacadePreservesExactReportsAndLocations() throws {
    let compiler = JSONPathCompiler()
    let evaluator = JSONPathEvaluator()
    let root = try JSONParser().parse(#"{"0":null,"é":9007199254740993,"e\u0301":2}"#)
    let compiled = try compiler.compileWithReport("$['0','é','é']")
    let report = try evaluator.evaluateWithReport(root, using: compiled.result)
    #expect(compiled.statistics[.compileWorkUnits] > 0)
    #expect(report.statistics[.nodes] == 4)
    #expect(report.result.map(\.location) == [[.key("0")], [.key("é")], [.key("é")]])
    #expect(report.result.map(\.value) == [.null, .number(JSONNumber(integer: Int64(9007199254740993))), .number(JSONNumber(integer: Int64(9007199254740993)))])
    let simple = try evaluator.evaluate(root, using: compiler.compile("$['0','é','é']"))
    #expect(simple.map(\.normalizedPath) == report.result.map(\.normalizedPath))
    #expect(try evaluator.evaluateWithReport(root, using: compiled.result).statistics == report.statistics)
}

@Test func pathPublicErrorsDistinguishSyntaxPolicyAndResources() throws {
    let compiler = JSONPathCompiler()
    let invalid: [(String, JSONPathCompilationFailure.Reason)] = [("$[", .invalidSyntax), ("$[9007199254740992]", .integerOutOfRange)]
    for (query, reason) in invalid {
        do { _ = try compiler.compile(query); Issue.record("invalid query accepted") }
        catch let failure as JSONPathCompilationFailure { #expect(failure.reason == reason) }
    }
    do { _ = try compiler.compile("$[?@ == 01]"); Issue.record("malformed literal accepted") }
    catch let failure as JSONPathCompilationFailure { #expect(failure.reason == .invalidSyntax && failure.byteOffset == 8) }
    let nested = "$[?" + String(repeating: "(", count: 32) + "@" + String(repeating: ")", count: 32) + "]"
    do { _ = try compiler.compile(nested); Issue.record("nesting policy bypassed") }
    catch let failure as JSONPathCompilationFailure { #expect(failure.reason == .nestingLimit) }
    var limits = JSONLimits.balanced; limits[.inputBytes] = 0
    do { _ = try JSONPathCompiler(limits: limits).compile("$"); Issue.record("resource refusal suppressed") }
    catch let failure as JSONFailure { #expect(failure.resource?.metric == .inputBytes) }
    limits = .balanced; limits[.compiledPlanBytes] = 0
    let plan = try compiler.compile("$")
    do { _ = try JSONPathEvaluator(limits: limits).evaluate(.null, using: plan); Issue.record("plan re-admission bypassed") }
    catch let failure as JSONFailure { #expect(failure.resource?.metric == .compiledPlanBytes) }
}

@Test func pathPublicFacadeCancellationAndIndependentReuse() async throws {
    let compiler = JSONPathCompiler(), evaluator = JSONPathEvaluator()
    let plan = try compiler.compile("$[?@ > 1]")
    let root = try JSONParser().parse("[0,1,2,3]")
    let expected = try evaluator.evaluateWithReport(root, using: plan)
    try await withThrowingTaskGroup(of: Bool.self) { group in
        for _ in 0..<4 {
            group.addTask {
                let result = try evaluator.evaluateWithReport(root, using: plan)
                return result.statistics == expected.statistics && result.result.map(\.normalizedPath) == ["$[2]", "$[3]"]
            }
        }
        for try await valid in group { #expect(valid) }
    }
    let cancelled = Task.detached {
        withUnsafeCurrentTask { $0?.cancel() }
        return try evaluator.evaluate(root, using: plan)
    }
    await #expect(throws: CancellationError.self) { _ = try await cancelled.value }
}
