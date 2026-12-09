// SPDX-License-Identifier: Apache-2.0
import JSON
@testable import JSONPath
import Testing

private func filter(_ input: String, _ query: String, limits: JSONLimits = .balanced) throws -> [JSONPathMatch] {
    let root = try JSONParser().parse(input)
    let plan = try JSONPathCompiler.compile(query).result
    return try JSONPathEvaluator.evaluate(root, using: plan, limits: limits).result
}

private func filterPaths(_ input: String, _ query: String) throws -> [String] {
    try filter(input, query).map(\.normalizedPath)
}

@Suite struct JSONPathFilterCases {
    @Test func filterExistenceIsNotJSONTruthiness() throws {
        let input = #"[{"x":null},{"x":false},{"x":0},{"x":""},{"x":[]},{"x":{}},{}]"#
        #expect(try filterPaths(input, "$[?@.x]") == (0..<6).map { "$[\($0)]" })
        #expect(try filterPaths(input, "$[?!@.x]") == ["$[6]"])
        #expect(try filterPaths(input, "$[?@.x == null]") == ["$[0]"])
        #expect(try filterPaths("[false,0,null,\"\",[],{}]", "$[?@]") == (0..<6).map { "$[\($0)]" })
        #expect(try filterPaths("null", "$[?@]").isEmpty)
    }

    @Test func filterRootBindingPrecedenceAndOccurrenceOrder() throws {
        let input = #"{"limit":10,"items":[{"n":9,"ok":true},{"n":10},{"n":11,"ok":true},{"n":3,"ok":false}]}"#
        #expect(try filterPaths(input, "$.items[?@.n < $.limit && @.ok == true || @.n == 10]") == ["$['items'][0]", "$['items'][1]"])
        #expect(try filterPaths(input, "$.items[?(@.n < $.limit || @.n == 10) && @.ok == true]") == ["$['items'][0]"])
        #expect(try filterPaths(input, "$.items[?!(@.n < $.limit),1,?@.n == 10]") == ["$['items'][1]", "$['items'][2]", "$['items'][1]", "$['items'][1]"])
        #expect(try filterPaths(#"{"z":2,"a":3,"b":1}"#, "$[?@ >= 2]") == ["$['z']", "$['a']"])
    }

    @Test func filterNothingComparisonsFollowRFC() throws {
        let input = #"[{},{"x":null},{"x":null,"y":null},{"x":1,"y":2},{"x":1,"y":1}]"#
        #expect(try filterPaths(input, "$[?@.x == @.y]") == ["$[0]", "$[2]", "$[4]"])
        #expect(try filterPaths(input, "$[?@.x != @.y]") == ["$[1]", "$[3]"])
        #expect(try filterPaths(input, "$[?@.x < @.y]") == ["$[3]"])
        #expect(try filterPaths(input, "$[?@.x <= @.y]") == ["$[0]", "$[2]", "$[3]", "$[4]"])
        #expect(try filterPaths(input, "$[?@.x >= @.y]") == ["$[0]", "$[2]", "$[4]"])
    }

    @Test func filterExactNumbersStringsAndStructuralEquality() throws {
        let input = #"[9007199254740993,9007199254740992,9.007199254740993e15,-0,0.0,"9007199254740993",true]"#
        #expect(try filterPaths(input, "$[?@ == 9007199254740993]") == ["$[0]", "$[2]"])
        #expect(try filterPaths(input, "$[?@ > 9007199254740992]") == ["$[0]", "$[2]"])
        #expect(try filterPaths(input, "$[?@ == -0.0]") == ["$[3]", "$[4]"])
        let strings = #"["é","e\u0301","😀","a","ab","\u0000",false]"#
        #expect(try filterPaths(strings, "$[?@ == 'é']") == ["$[0]"])
        #expect(try filterPaths(strings, "$[?@ < 'é']") == ["$[1]", "$[3]", "$[4]", "$[5]"])
        #expect(try filterPaths(strings, #"$[?@ == '\u0000']"#) == ["$[5]"])
        let structures = #"[{"l":{"x":1,"y":2},"r":{"y":2.0,"x":1}},{"l":[1,2],"r":[2,1]},{"l":true,"r":1}]"#
        #expect(try filterPaths(structures, "$[?@.l == @.r]") == ["$[0]"])
        #expect(try filterPaths(structures, "$[?@.l <= @.r]") == ["$[0]"])
    }

    @Test func filterLengthUsesUnicodeScalarsAndValueKinds() throws {
        let input = #"["e\u0301","é","😀",[0,1],{"a":1,"b":2},null,2,true,""]"#
        #expect(try filterPaths(input, "$[?length(@) == 2]") == ["$[0]", "$[3]", "$[4]"])
        #expect(try filterPaths(input, "$[?length(@) == 1]") == ["$[1]", "$[2]"])
        #expect(try filterPaths(input, "$[?length(@) == @.missing]") == ["$[5]", "$[6]", "$[7]"])
        #expect(try filterPaths(input, "$[?length(length(@)) == @.missing]") == (0..<9).map { "$[\($0)]" })
        #expect(try filterPaths("[0]", "$[?length('é') == 2]") == ["$[0]"])
    }

    @Test func filterCountAndValueConsumeOrderedNodelists() throws {
        let input = #"[[null],[1,2],[],[3],[4,4]]"#
        #expect(try filterPaths(input, "$[?count(@[0,0]) == 2]") == ["$[0]", "$[1]", "$[3]", "$[4]"])
        #expect(try filterPaths(input, "$[?count(@[*]) == 0]") == ["$[2]"])
        #expect(try filterPaths(input, "$[?value(@[*]) == null]") == ["$[0]"])
        #expect(try filterPaths(input, "$[?value(@[*]) == @.missing]") == ["$[1]", "$[2]", "$[4]"])
        #expect(try filterPaths(input, "$[?value(@[0,0]) == @.missing]") == (0..<5).map { "$[\($0)]" })
        #expect(try filterPaths(input, "$[?count(@) == 1]") == (0..<5).map { "$[\($0)]" })
        #expect(try filterPaths(#"[{"children":[{"n":1}]},{"children":[]}]"#, "$[?@..n]") == ["$[0]"])
    }

    @Test func filterRejectsIllTypedOrUnsupportedGrammarBeforeEvaluation() throws {
        for query in ["$[?true]", "$[?null]", "$[?length(@)]", "$[?@[*] == 1]",
                      "$[?count(1) == 1]", "$[?length(@[*]) == 1]", "$[?value('x') == 1]",
                      "$[?length () == 1]", "$[?length(@,@) == 1]", "$[?unknown(@)]",
                      "$[?!@ == 1]", "$[?!!@]", "$[?@ = 1]", "$[?@ == 01]", "$[?@ == 1e]",
                      "$[?@ == []]", "$[?@ && ]", "$[?(@]", "$[?@ == truex]"] {
            #expect(throws: (any Error).self) { _ = try JSONPathCompiler.compile(query) }
        }
        for query in ["$[?match(@,'x') == true]", "$[?length(search(@,'x')) == 1]",
                      "$[?match(@[*],'x')]", "$[?search(@,match(@,'x'))]", "$[?match(@)]"] {
            #expect(throws: JSONPathSyntaxFailure.self) { _ = try JSONPathCompiler.compile(query) }
        }
        #expect(try filterPaths("[\"x\",\"xx\"]", "$[?match(@,'x')]") == ["$[0]"])
    }

    @Test func filterSingleLedgerAndLiteralReadmission() throws {
        let root = try JSONParser().parse(#"[{"n":100},{"n":101},{"n":99}]"#)
        let plan = try JSONPathCompiler.compile("$[?@.n >= 100 && count(@.*) == 1]").result
        let report = try JSONPathEvaluator.evaluate(root, using: plan)
        #expect(report.result.map(\.normalizedPath) == ["$[0]", "$[1]"])
        #expect(report.statistics[.nodes] == 9) // 7 source nodes + two literal values; embedded queries do not readmit.
        var limits = JSONLimits.balanced
        let metrics: [JSONResourceMetric] = [.workUnits, .evaluationWorkUnits, .compiledPlanBytes, .nodes, .outputBytes]
        for metric in metrics { limits[metric] = report.statistics[metric] }
        limits[.retainedBytes] = report.statistics.peakLogicalRetainedBytes
        #expect(try JSONPathEvaluator.evaluate(root, using: plan, limits: limits).statistics == report.statistics)
        for metric in metrics + [.retainedBytes] {
            var smaller = limits; smaller[metric] -= 1
            do { _ = try JSONPathEvaluator.evaluate(root, using: plan, limits: smaller); Issue.record("accepted \(metric)") }
            catch let failure as JSONFailure { #expect(failure.resource?.metric == metric) }
        }
        let stringPlan = try JSONPathCompiler.compile("$[?@ == 'long']").result
        var stringLimits = JSONLimits.balanced; stringLimits[.stringBytes] = 3
        do { _ = try JSONPathEvaluator.evaluate(.array([]), using: stringPlan, limits: stringLimits); Issue.record("unadmitted literal") }
        catch let failure as JSONFailure { #expect(failure.resource?.metric == .stringBytes) }
        var keyLimits = JSONLimits.balanced; keyLimits[.keyBytes] = 0
        #expect(try JSONPathCompiler.compile("$[?@ == 'long']", limits: keyLimits).result.segments.count == 1)
        let countPlan = try JSONPathCompiler.compile("$[?count(@[*]) > 0]").result
        var numberLimits = JSONLimits.balanced; numberLimits[.numberDigits] = 1
        let eleven = JSON.array([.array(Array(repeating: .null, count: 11))])
        do { _ = try JSONPathEvaluator.evaluate(eleven, using: countPlan, limits: numberLimits); Issue.record("derived number escaped limits") }
        catch let failure as JSONFailure { #expect(failure.resource?.metric == .numberDigits) }
        let framesPlan = try JSONPathCompiler.compile("$[?@..n]").result
        var frameLimits = JSONLimits.balanced; frameLimits[.evaluationFrames] = 3
        do { _ = try JSONPathEvaluator.evaluate(try JSONParser().parse(#"[{"a":{"n":1}}]"#), using: framesPlan, limits: frameLimits); Issue.record("nested traversal escaped frame cap") }
        catch let failure as JSONFailure { #expect(failure.resource?.metric == .evaluationFrames) }
    }

    @Test func filterShortCircuitAndNestingAreBounded() throws {
        let root = try JSONParser().parse(#"[[0,1,2,3,4,5]]"#)
        let early = try JSONPathCompiler.compile("$[?@ || count(@[*]) == 0]").result
        let late = try JSONPathCompiler.compile("$[?!@ || count(@[*]) == 0]").result
        let a = try JSONPathEvaluator.evaluate(root, using: early)
        let b = try JSONPathEvaluator.evaluate(root, using: late)
        #expect(a.result.count == 1 && b.result.isEmpty)
        #expect(a.statistics[.evaluationWorkUnits] < b.statistics[.evaluationWorkUnits])
        var limits = JSONLimits.balanced; limits[.evaluationWorkUnits] = a.statistics[.evaluationWorkUnits]
        #expect(try JSONPathEvaluator.evaluate(root, using: early, limits: limits).result.count == 1)
        #expect(throws: JSONFailure.self) { _ = try JSONPathEvaluator.evaluate(root, using: late, limits: limits) }
        let flat = "$[?" + Array(repeating: "@", count: 100).joined(separator: " && ") + "]"
        #expect(try filterPaths("[0]", flat) == ["$[0]"])
        let deep = "$[?" + String(repeating: "(", count: 33) + "@" + String(repeating: ")", count: 33) + "]"
        do { _ = try JSONPathCompiler.compile(deep); Issue.record("unbounded nesting admitted") }
        catch let failure as JSONPathSyntaxFailure { #expect(failure.reason == .nestingLimit) }
    }

    @Test func pathFilterPlanHasIndependentConcurrentInvocations() async throws {
        let plan = try JSONPathCompiler.compile("$[?count(@[*]) > 1]").result
        let root = try JSONParser().parse("[[0],[0,1],[0,1,2]]")
        let expected = try JSONPathEvaluator.evaluate(root, using: plan)
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try JSONPathEvaluator.evaluate(root, using: plan)
        }
        await #expect(throws: CancellationError.self) { _ = try await cancelled.value }
        try await withThrowingTaskGroup(of: Bool.self) { group in
            for i in 0..<8 {
                group.addTask {
                    if i % 2 == 0 {
                        let report = try JSONPathEvaluator.evaluate(root, using: plan)
                        return report.result.map(\.normalizedPath) == ["$[1]", "$[2]"] && report.statistics == expected.statistics
                    }
                    var limits = JSONLimits.balanced; limits[.evaluationWorkUnits] = 1
                    do { _ = try JSONPathEvaluator.evaluate(root, using: plan, limits: limits); return false }
                    catch let failure as JSONFailure { return failure.resource?.metric == .evaluationWorkUnits }
                }
            }
            for try await valid in group { #expect(valid) }
        }
    }
}
