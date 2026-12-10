// SPDX-License-Identifier: Apache-2.0
import JSON
@testable import JSONPath
import Testing

private func nestedPaths(_ source: String, _ query: String, limits: JSONLimits = .balanced) throws -> [String] {
    let root = try JSONParser().parse(source)
    let plan = try JSONPathCompiler.compile(query).result
    return try JSONPathEvaluator.evaluate(root, using: plan, limits: limits).result.map(\.normalizedPath)
}

@Suite struct JSONPathNestedFilterCases {
    @Test func nestedFilterShadowsCurrentButPreservesRootAndOuterBinding() throws {
        let input = #"{"limit":10,"groups":[{"enabled":true,"limit":100,"children":[{"score":12,"enabled":false}]},{"enabled":false,"children":[{"score":12,"enabled":true}]},{"enabled":true,"children":[{"score":8,"limit":0}]},{"enabled":true,"children":[]}]}"#
        let query = "$.groups[?@.children[?@.score >= $.limit] && @.enabled == true]"
        #expect(try nestedPaths(input, query) == ["$['groups'][0]"])
        // Evaluate two sibling nested queries, then return to the outer candidate.
        #expect(try nestedPaths(input, "$.groups[?@.children[?@.score >= $.limit] && !@.children[?@.enabled == true] && @.enabled == true]") == ["$['groups'][0]"])
        // An absolute embedded query starts at the same document, not the group.
        #expect(try nestedPaths(input, "$.groups[?@.enabled == true && $.groups[?@.enabled == false]]") == ["$['groups'][0]", "$['groups'][2]", "$['groups'][3]"])
    }

    @Test func nestedFilterThreeLevelsRestoreEachCurrentScope() throws {
        let input = #"{"limit":2,"groups":[{"tag":"outer","children":[{"tag":"child","leaves":[{"n":3,"tag":"leaf"}]}]},{"tag":"wrong","children":[{"tag":"child","leaves":[{"n":3,"tag":"leaf"}]}]},{"tag":"outer","children":[{"tag":"wrong","leaves":[{"n":3,"tag":"leaf"}]}]},{"tag":"outer","children":[{"tag":"child","leaves":[{"n":1,"tag":"leaf"}]}]}]}"#
        let query = "$.groups[?@.children[?@.leaves[?@.n > $.limit && @.tag == 'leaf'] && @.tag == 'child'] && @.tag == 'outer']"
        #expect(try nestedPaths(input, query) == ["$['groups'][0]"])
    }

    @Test func nestedFilterFunctionsPreserveOccurrenceCountsAndNothing() throws {
        let input = #"[{"children":[null,1]},{"children":[1]},{"children":[null,null]},{"children":[]},{}]"#
        #expect(try nestedPaths(input, "$[?count(@.children[?@ == null,?@ == null]) == 2]") == ["$[0]"])
        #expect(try nestedPaths(input, "$[?value(@.children[?@ == null]) == null]") == ["$[0]"])
        #expect(try nestedPaths(input, "$[?value(@.children[?@ == null]) == @.absent]") == ["$[1]", "$[2]", "$[3]", "$[4]"])
        #expect(try nestedPaths(input, "$[?!@.children[?@ == null]]") == ["$[1]", "$[3]", "$[4]"])
        #expect(try nestedPaths(input, "$[?@.children[?@ == null],0,?@.children[?@ == null]]") == ["$[0]", "$[2]", "$[0]", "$[0]", "$[2]"])
    }

    @Test func nestedFilterDescendantsAndObjectOrder() throws {
        let input = #"{"z":{"a":{"flag":true}},"a":{"items":[{"flag":true},{"flag":false}]},"b":{"items":[]},"c":null}"#
        #expect(try nestedPaths(input, "$[?count(@..[?@.flag == true]) == 1]") == ["$['z']", "$['a']"])
        #expect(try nestedPaths(input, "$[?@..[?@.flag == true]]..[?@.flag == true]") == ["$['z']['a']", "$['a']['items'][0]"])
        #expect(try nestedPaths(#"[{"children":{"z":null,"a":true}},{"children":{"x":false}}]"#, "$[?count(@.children[?@]) == 2].children[?@]") == ["$[0]['children']['z']", "$[0]['children']['a']"])
    }

    @Test func nestedFilterRejectsInvalidGrammarAndNonSingularCoercion() throws {
        for query in ["$[?@.children[?]]", "$[?@.children[?@ && ]]", "$[?@.children[?@] == 1]",
                      "$[?length(@.children[?@]) == 1]", "$[?count(@.children[?true]) == 1]",
                      "$[?@.children[?@.x == 1]", "$[?@.children[?@.x == 1],]", "$[?@.children[?@@]]"] {
            #expect(throws: JSONPathSyntaxFailure.self) { _ = try JSONPathCompiler.compile(query) }
        }
        for query in ["$[?@.children[?match(@,'x') == true]]", "$[?@.children[?search(@,match(@,'x'))]]"] {
            #expect(throws: JSONPathSyntaxFailure.self) { _ = try JSONPathCompiler.compile(query) }
        }
        #expect(try nestedPaths(#"[{"children":["x"]},{"children":["xx"]}]"#, "$[?@.children[?match(@,'x')]]") == ["$[0]"])
    }

    @Test func nestedFilterCombinedGrammarDepthIsInclusive() throws {
        func query(_ depth: Int) -> String {
            "$" + String(repeating: "[?@", count: depth) + String(repeating: "]", count: depth)
        }
        let deepestReport = try JSONPathCompiler.compile(query(32))
        let deepest = deepestReport.result
        // The 32-scope portable compiler must account for its suspended
        // continuation storage and all work in the same invocation ledger.
        var exact = JSONLimits.balanced
        let metrics: [JSONResourceMetric] = [.workUnits, .compileWorkUnits, .compiledPlanBytes]
        for metric in metrics { exact[metric] = deepestReport.statistics[metric] }
        exact[.retainedBytes] = deepestReport.statistics.peakLogicalRetainedBytes
        let replay = try JSONPathCompiler.compile(query(32), limits: exact)
        #expect(replay.result == deepest && replay.statistics == deepestReport.statistics)
        for metric in metrics + [.retainedBytes] {
            var smaller = exact; smaller[metric] -= 1
            do { _ = try JSONPathCompiler.compile(query(32), limits: smaller); Issue.record("nested compiler capacity accepted: \(metric)") }
            catch let failure as JSONFailure { #expect(failure.resource?.metric == metric) }
        }
        var root: JSON = .null
        for _ in 0..<32 { root = .array([root]) }
        #expect(try JSONPathEvaluator.evaluate(root, using: deepest).result.map(\.normalizedPath) == ["$[0]"])
        do { _ = try JSONPathCompiler.compile(query(33)); Issue.record("unbounded nested filters admitted") }
        catch let failure as JSONPathSyntaxFailure { #expect(failure.reason == .nestingLimit) }
        var limits = JSONLimits.balanced; limits[.evaluationFrames] = 2
        #expect(try JSONPathCompiler.compile(query(2), limits: limits).result.segments.count == 1)
        do { _ = try JSONPathCompiler.compile(query(3), limits: limits); Issue.record("ignored caller depth ceiling") }
        catch let failure as JSONFailure { #expect(failure.resource?.metric == .evaluationFrames) }
        // Outermost filter plus two nested grouping scopes consume the same cap.
        do { _ = try JSONPathCompiler.compile("$[?((@))]", limits: limits); Issue.record("grouping escaped shared depth") }
        catch let failure as JSONFailure { #expect(failure.resource?.metric == .evaluationFrames) }
    }

    @Test func nestedFilterReadmissionAndEvaluationShareOneLedger() throws {
        let root = try JSONParser().parse(#"[{"children":[{"n":1},{"n":2}]},{"children":[{"n":3}]}]"#)
        let plan = try JSONPathCompiler.compile("$[?count(@.children[?@.n > 1,?@.n > 1]) >= 2]").result
        let report = try JSONPathEvaluator.evaluate(root, using: plan)
        #expect(report.result.map(\.normalizedPath) == ["$[0]", "$[1]"])
        #expect(report.statistics[.nodes] == 14) // 11 original nodes + 3 literal nodes.
        let metrics: [JSONResourceMetric] = [.workUnits, .evaluationWorkUnits, .compiledPlanBytes, .nodes, .outputBytes]
        var limits = JSONLimits.balanced
        for metric in metrics { limits[metric] = report.statistics[metric] }
        limits[.retainedBytes] = report.statistics.peakLogicalRetainedBytes
        let exact = try JSONPathEvaluator.evaluate(root, using: plan, limits: limits)
        #expect(exact.statistics == report.statistics)
        #expect(exact.result.map(\.normalizedPath) == report.result.map(\.normalizedPath))
        for metric in metrics + [.retainedBytes] {
            var less = limits; less[metric] -= 1
            do { _ = try JSONPathEvaluator.evaluate(root, using: plan, limits: less); Issue.record("nested failure was suppressed: \(metric)") }
            catch let failure as JSONFailure { #expect(failure.resource?.metric == metric) }
        }
        let shallow = try JSONPathCompiler.compile("$[?@.children[?@.n]]").result
        var frames = JSONLimits.balanced; frames[.evaluationFrames] = 4
        #expect(try JSONPathEvaluator.evaluate(root, using: shallow, limits: frames).result.count == 2)
        frames[.evaluationFrames] = 3
        do { _ = try JSONPathEvaluator.evaluate(root, using: shallow, limits: frames); Issue.record("nested query frame escaped") }
        catch let failure as JSONFailure { #expect(failure.resource?.metric == .evaluationFrames) }
        let descendant = try JSONPathCompiler.compile("$[?@.children..[?@.n]]").result
        frames[.evaluationFrames] = 4
        #expect(try JSONPathEvaluator.evaluate(.array([]), using: descendant, limits: frames).result.isEmpty)
        do { _ = try JSONPathEvaluator.evaluate(root, using: descendant, limits: frames); Issue.record("active descendant/filter frames escaped") }
        catch let failure as JSONFailure { #expect(failure.resource?.metric == .evaluationFrames) }
    }

    @Test func nestedFilterCancellationAndConcurrentReuseAreIndependent() async throws {
        let plan = try JSONPathCompiler.compile("$[?@.children[?@ > 2] && count(@.children[?@ > 2]) == 1]").result
        let root = try JSONParser().parse(#"[{"children":[1,3]},{"children":[3,4]},{"children":[0]}]"#)
        let expected = try JSONPathEvaluator.evaluate(root, using: plan)
        #expect(expected.result.map(\.normalizedPath) == ["$[0]"])
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try JSONPathEvaluator.evaluate(root, using: plan)
        }
        await #expect(throws: CancellationError.self) { _ = try await cancelled.value }
        try await withThrowingTaskGroup(of: Bool.self) { group in
            for i in 0..<8 {
                group.addTask {
                    if i % 2 == 0 {
                        let actual = try JSONPathEvaluator.evaluate(root, using: plan)
                        return actual.result.map(\.normalizedPath) == ["$[0]"] && actual.statistics == expected.statistics
                    }
                    var limits = JSONLimits.balanced; limits[.evaluationWorkUnits] = expected.statistics[.evaluationWorkUnits] - 1
                    do { _ = try JSONPathEvaluator.evaluate(root, using: plan, limits: limits); return false }
                    catch let failure as JSONFailure { return failure.resource?.metric == .evaluationWorkUnits }
                }
            }
            for try await valid in group { #expect(valid) }
        }
    }
}
