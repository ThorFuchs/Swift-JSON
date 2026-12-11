// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONPath
import Testing

private func dxbPathFailure<T>(_ body: () throws -> T) throws -> JSONFailure? {
    do { _ = try body(); return nil }
    catch let failure as JSONFailure { return failure }
}

@Test func dxbPathPlanPreservesOccurrencesTypedPathsAndReports() throws {
    let root = try JSON.parse(#"{"0":null,"é":1,"e\u0301":2,"n":9007199254740993}"#)
    let plan = try JSONPathCompiler().compile("$['0','0','é','e\u{301}','n']")
    let expected = try JSONPathEvaluator().evaluateWithReport(root, using: plan)
    let actual = try plan.evaluateWithReport(root)
    #expect(actual.statistics == expected.statistics)
    #expect(actual.result.map(\.value) == expected.result.map(\.value))
    #expect(actual.result.map(\.location) == expected.result.map(\.location))
    #expect(actual.result.map(\.normalizedPath) == expected.result.map(\.normalizedPath))
    #expect(actual.result.count == 5 && actual.result[0].location == [.key("0")])
    #expect(actual.result[0].location == actual.result[1].location && actual.result[0].value == .null)
    #expect(actual.result[2].location != actual.result[3].location)
    #expect(try plan.evaluate(root).map(\.normalizedPath) == actual.result.map(\.normalizedPath))
    #expect(try JSONPathCompiler().compile("$.absent").evaluate(root).isEmpty)
}

@Test func dxbPathPlanReadmissionAndInclusiveLimits() throws {
    let root = try JSON.parse("[1,2,null]")
    let plan = try JSONPathCompiler(limits: .offline).compile("$[0,0,2]")
    let full = try plan.evaluateWithReport(root)
    for (metric, amount) in [(JSONResourceMetric.workUnits, full.statistics[.workUnits]),
                             (.retainedBytes, full.statistics.peakLogicalRetainedBytes),
                             (.outputBytes, full.statistics[.outputBytes])] {
        #expect(amount > 0)
        var limits = JSONLimits.balanced; limits[metric] = amount
        #expect(try plan.evaluateWithReport(root, limits: limits).statistics == full.statistics)
        limits[metric] -= 1
        let failure = try dxbPathFailure { try JSONPathEvaluator(limits: limits).evaluateWithReport(root, using: plan) }
        #expect(failure?.resource?.metric == metric)
        #expect(try dxbPathFailure { try plan.evaluateWithReport(root, limits: limits) } == failure)
        #expect(try dxbPathFailure { try plan.evaluate(root, limits: limits) } == failure)
    }
    var limits = JSONLimits.balanced; limits[.compiledPlanBytes] = 0
    let failure = try dxbPathFailure { try plan.evaluate(root, limits: limits) }
    #expect(failure?.resource?.metric == .compiledPlanBytes)
}

@Test func dxbSharedPathPlanCancellationAndIndependentReuse() async throws {
    let plan = try JSONPathCompiler().compile("$[*]")
    let root = try JSON.parse("[1,null,2]")
    let expected = try plan.evaluateWithReport(root)
    let cancelled = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        #expect(throws: CancellationError.self) { try plan.evaluate(root) }
        #expect(throws: CancellationError.self) { try plan.evaluateWithReport(root) }
    }
    await cancelled.value
    try await withThrowingTaskGroup(of: Bool.self) { group in
        for _ in 0..<4 {
            group.addTask {
                let actual = try plan.evaluateWithReport(root)
                return actual.statistics == expected.statistics && actual.result.map(\.normalizedPath) == expected.result.map(\.normalizedPath)
            }
        }
        for try await same in group { #expect(same) }
    }
}
