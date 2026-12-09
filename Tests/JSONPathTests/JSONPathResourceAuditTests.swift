// SPDX-License-Identifier: Apache-2.0
import JSON
@testable import JSONPath
import Testing

private func chain(_ depth: Int) -> JSON {
    var root: JSON = .null
    for _ in 0..<depth { root = .array([root]) }
    return root
}

private func requiresResource(_ metric: JSONResourceMetric, _ body: () throws -> Void) throws {
    do { try body(); Issue.record("expected resource refusal: \(metric)") }
    catch let failure as JSONFailure { #expect(failure.resource?.metric == metric) }
}

@Test func pathAuditDeepDescendantsAccountForPathCopies() throws {
    let plan = try JSONPathCompiler.compile("$..[0]").result
    let absent = try JSONPathCompiler.compile("$..missing").result
    var priorWork: UInt64 = 0, priorPeak: UInt64 = 0
    for depth in [32, 64, 128, 256] {
        let root = chain(depth)
        let report = try JSONPathEvaluator.evaluate(root, using: plan, limits: .offline)
        #expect(report.result.count == depth)
        #expect(report.result.last?.normalizedPath == "$" + String(repeating: "[0]", count: depth))
        #expect(report.statistics[.nodes] == UInt64(depth + 1))
        #expect(report.statistics[.outputBytes] == UInt64(depth + 3 * depth * (depth + 1) / 2))
        let noMatch = try JSONPathEvaluator.evaluate(root, using: absent, limits: .offline)
        #expect(noMatch.result.isEmpty && noMatch.statistics[.outputBytes] == 0)
        #expect(noMatch.statistics[.nodes] == UInt64(depth + 1))
        let work = report.statistics[.evaluationWorkUnits], peak = report.statistics.peakLogicalRetainedBytes
        if priorWork != 0 {
            // Path copies and simultaneous ancestor paths make the deep-chain
            // case quadratic, not linear; both work and retention are metered.
            #expect(work > 3 * priorWork && work < 5 * priorWork)
            #expect(peak > 3 * priorPeak && peak < 5 * priorPeak)
        }
        priorWork = work; priorPeak = peak
        print("JSONPATH_DEPTH_AUDIT depth=\(depth) work=\(work) peak=\(peak) output=\(report.statistics[.outputBytes]) emptyWork=\(noMatch.statistics[.evaluationWorkUnits])")
    }
    let root = chain(256)
    var limits = JSONLimits.offline
    limits[.evaluationFrames] = 257
    #expect(try JSONPathEvaluator.evaluate(root, using: plan, limits: limits).result.count == 256)
    limits[.evaluationFrames] = 256
    try requiresResource(.evaluationFrames) { _ = try JSONPathEvaluator.evaluate(root, using: plan, limits: limits) }
    limits = .offline; limits[.pointerTokens] = 255
    try requiresResource(.pointerTokens) { _ = try JSONPathEvaluator.evaluate(root, using: absent, limits: limits) }
    limits = .offline; limits[.maxDepth] = 255
    try requiresResource(.maxDepth) { _ = try JSONPathEvaluator.evaluate(root, using: absent, limits: limits) }
}

@Test func pathAuditDuplicateAmplificationHasExactFiniteBoundaries() throws {
    for depth in [4, 8, 12] {
        let root = chain(depth)
        let plan = try JSONPathCompiler.compile("$" + String(repeating: "[0,0]", count: depth)).result
        let report = try JSONPathEvaluator.evaluate(root, using: plan, limits: .offline)
        let count = 1 << depth
        #expect(report.result.count == count)
        #expect(report.result.allSatisfy { $0.value == .null && $0.normalizedPath == "$" + String(repeating: "[0]", count: depth) })
        #expect(report.statistics[.nodes] == UInt64(depth + 1))
        #expect(report.statistics[.outputBytes] == UInt64(count * (1 + 3 * depth)))
        var limits = JSONLimits.offline
        let metrics: [JSONResourceMetric] = [.workUnits, .evaluationWorkUnits, .compiledPlanBytes, .outputBytes]
        for metric in metrics { limits[metric] = report.statistics[metric] }
        limits[.retainedBytes] = report.statistics.peakLogicalRetainedBytes
        #expect(try JSONPathEvaluator.evaluate(root, using: plan, limits: limits).statistics == report.statistics)
        for metric in metrics + [.retainedBytes] {
            var smaller = limits; smaller[metric] -= 1
            try requiresResource(metric) { _ = try JSONPathEvaluator.evaluate(root, using: plan, limits: smaller) }
        }
        print("JSONPATH_AMPLIFICATION_AUDIT depth=\(depth) occurrences=\(count) work=\(report.statistics[.evaluationWorkUnits]) peak=\(report.statistics.peakLogicalRetainedBytes) output=\(report.statistics[.outputBytes])")
    }
}

@Test func pathAuditMixedGrammarDepthAndRuntimeFramesAreDistinct() throws {
    // One filter plus 31 nested grouping scopes. Each grouping adds a NOT
    // and an AND node, so evaluation admits more frames than the compiler.
    func source(_ groups: Int) -> String {
        "$[?" + String(repeating: "!(@ && ", count: groups) + "@" + String(repeating: ")", count: groups) + "]"
    }
    let root = JSON.array([.null])
    let plan = try JSONPathCompiler.compile(source(31), limits: .offline).result
    let complete = try JSONPathEvaluator.evaluate(root, using: plan, limits: .offline)
    #expect(complete.result.isEmpty)
    var limits = JSONLimits.offline; limits[.evaluationFrames] = 64
    #expect(try JSONPathEvaluator.evaluate(root, using: plan, limits: limits).statistics == complete.statistics)
    limits[.evaluationFrames] = 63
    try requiresResource(.evaluationFrames) { _ = try JSONPathEvaluator.evaluate(root, using: plan, limits: limits) }
    limits = .offline; limits[.evaluationFrames] = 32
    #expect(try JSONPathCompiler.compile(source(31), limits: limits).result.segments.count == 1)
    limits[.evaluationFrames] = 31
    try requiresResource(.evaluationFrames) { _ = try JSONPathCompiler.compile(source(31), limits: limits) }
    do { _ = try JSONPathCompiler.compile(source(32), limits: .offline); Issue.record("recursive grammar exceeded ceiling") }
    catch let failure as JSONPathSyntaxFailure { #expect(failure.reason == .nestingLimit) }
}

@Test func pathAuditRegexAdversarialFailureDoesNotPublishEvenUnderNegation() throws {
    let plan = try JSONPathCompiler.compile("$[?!match(@,'(a|aa)+b')]").result
    let expensive = JSON.array([.string("c"), .string(String(repeating: "a", count: 40) + "!")])
    var limits = JSONLimits.offline; limits[.regexSearchWorkUnits] = 2000
    // The first candidate would be selected. A terminal refusal on the second
    // still cannot publish the already accumulated result.
    try requiresResource(.regexSearchWorkUnits) { _ = try JSONPathEvaluator.evaluate(expensive, using: plan, limits: limits) }
    let easy = JSON.array([.string("c"), .string("ab"), .string("d")])
    let first = try JSONPathEvaluator.evaluate(easy, using: plan, limits: limits)
    #expect(first.result.map(\.normalizedPath) == ["$[0]", "$[2]"])
    limits[.aggregateRegexWorkUnits] = first.statistics[.aggregateRegexWorkUnits]
    #expect(try JSONPathEvaluator.evaluate(easy, using: plan, limits: limits).statistics == first.statistics)
    limits[.aggregateRegexWorkUnits] -= 1
    try requiresResource(.aggregateRegexWorkUnits) { _ = try JSONPathEvaluator.evaluate(easy, using: plan, limits: limits) }
    #expect(try JSONPathEvaluator.evaluate(easy, using: plan, limits: .offline).result.map(\.normalizedPath) == ["$[0]", "$[2]"])
}
