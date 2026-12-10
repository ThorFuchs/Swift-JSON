// SPDX-License-Identifier: Apache-2.0
import JSON
@testable import JSONPath
import Testing

private func runPath(_ root: JSON, _ query: String, limits: JSONLimits = .balanced) throws -> [JSONPathMatch] {
    let plan = try JSONPathCompiler.compile(query).result
    return try JSONPathEvaluator.evaluate(root, using: plan, limits: limits).result
}

private func paths(_ root: JSON, _ query: String) throws -> [String] {
    try runPath(root, query).map(\.normalizedPath)
}

@Suite struct JSONPathEvaluatorCases {
    @Test func pathRootAndPresence() throws {
        let root = try JSONParser().parse(#"{"x":null,"0":false}"#)
        let whole = try runPath(root, "$")
        #expect(whole.count == 1 && whole.first?.value == root)
        #expect(whole.first?.location == [] && whole.first?.normalizedPath == "$")
        let present = try runPath(root, "$.x")
        #expect(present.count == 1 && present.first?.value == .null)
        #expect(present.first?.location == [.key("x")])
        #expect(try runPath(root, "$.missing").isEmpty)
        #expect(try paths(root, "$['0',0]") == ["$['0']"])
        #expect(try paths(.null, "$..*").isEmpty)
        #expect(try runPath(.null, "$").first?.value == .null)
    }

    @Test func pathSelectorOccurrenceOrderAndTypes() throws {
        let root = try JSONParser().parse(#"{"z":[10,20],"a":[30,40]}"#)
        #expect(try paths(root, "$['z','a','z'][1,0,1]") == [
            "$['z'][1]", "$['z'][0]", "$['z'][1]", "$['a'][1]", "$['a'][0]", "$['a'][1]",
            "$['z'][1]", "$['z'][0]", "$['z'][1]"])
        #expect(try paths(root, "$.*") == ["$['z']", "$['a']"])
        #expect(try paths(root, "$['z'][*,0,'0']") == ["$['z'][0]", "$['z'][1]", "$['z'][0]"])
        let values = try runPath(root, "$.a[-1]")
        #expect(values.first?.location == [.key("a"), .index(1)])
        #expect(values.first?.value == .number(40))
    }

    @Test func pathDescendantPreorderAndSelectorApplication() throws {
        let root = try JSONParser().parse(#"{"o":{"j":1,"k":2},"a":[5,3,[{"j":4},{"k":6}]]}"#)
        #expect(try paths(root, "$..j") == ["$['o']['j']", "$['a'][2][0]['j']"])
        #expect(try paths(root, "$.a..[0,1]") == ["$['a'][0]", "$['a'][1]", "$['a'][2][0]", "$['a'][2][1]"])
        #expect(try paths(root, "$..*") == ["$['o']", "$['a']", "$['o']['j']", "$['o']['k']",
            "$['a'][0]", "$['a'][1]", "$['a'][2]", "$['a'][2][0]", "$['a'][2][1]",
            "$['a'][2][0]['j']", "$['a'][2][1]['k']"])
        #expect(try paths(root, "$['o','o']..['j','j']") == Array(repeating: "$['o']['j']", count: 4))
    }

    @Test func pathSliceClippingAndReverseSentinel() throws {
        let array = try JSONParser().parse("[0,1,2,3,4,5,6]")
        let cases: [(String, [Int])] = [
            ("$[:]", [0,1,2,3,4,5,6]), ("$[1:5:2]", [1,3]), ("$[5:1:-2]", [5,3]),
            ("$[::-1]", [6,5,4,3,2,1,0]), ("$[:-1:-1]", []), ("$[-1::-2]", [6,4,2,0]),
            ("$[-99:99]", [0,1,2,3,4,5,6]), ("$[99:-99:-3]", [6,3,0]),
            ("$[::0]", []), ("$[::9007199254740991]", [0]), ("$[::-9007199254740991]", [6]),
            ("$[9007199254740991]", []), ("$[-9007199254740991]", []), ("$[-7]", [0]),
            ("$[-8]", []), ("$[9007199254740991:-9007199254740991:-1]", [6,5,4,3,2,1,0])]
        for (query, expected) in cases {
            #expect(try paths(array, query) == expected.map { "$[\($0)]" }, "\(query)")
            #expect(try paths(.array([]), query).isEmpty)
        }
        #expect(try paths(.string("abc"), "$[:]").isEmpty)
    }

    @Test func pathCanonicalEscapingRoundTripsAndKeepsScalars() throws {
        let root = try JSONParser().parse(#"{"é":1,"e\u0301":2,"0":3,"'\\\"/\u0000\b\t\n\u000b\f\r\u001f😀":4,"":5}"#)
        let result = try runPath(root, "$.*")
        let expected = ["$['é']", "$['e\u{301}']", "$['0']",
            #"$['\'\\"/\u0000\b\t\n\u000b\f\r\u001f😀']"#, "$['']"]
        #expect(result.map { Array($0.normalizedPath.utf8) } == expected.map { Array($0.utf8) })
        #expect(result[0].location != result[1].location)
        for item in result {
            let again = try runPath(root, item.normalizedPath)
            #expect(again.count == 1 && again.first?.location == item.location && again.first?.value == item.value)
        }
    }

    @Test func pathOneRootAdmissionAndInclusiveLedger() throws {
        let root = try JSONParser().parse(#"{"a":[1,null,3],"b":{"a":4}}"#)
        let plan = try JSONPathCompiler.compile("$..a[*,0]").result
        let measured = try JSONPathEvaluator.evaluate(root, using: plan)
        #expect(measured.result.count == 4)
        #expect(measured.statistics[.nodes] == 7) // only the original root graph
        #expect(measured.statistics[.outputBytes] == UInt64(measured.result.reduce(0) { $0 + $1.normalizedPath.utf8.count }))
        var limits = JSONLimits.balanced
        let metrics: [JSONResourceMetric] = [.workUnits, .evaluationWorkUnits, .compiledPlanBytes, .outputBytes, .nodes]
        for metric in metrics { limits[metric] = measured.statistics[metric] }
        limits[.retainedBytes] = measured.statistics.peakLogicalRetainedBytes
        let exact = try JSONPathEvaluator.evaluate(root, using: plan, limits: limits)
        #expect(exact.result.map(\.normalizedPath) == measured.result.map(\.normalizedPath))
        #expect(exact.statistics == measured.statistics)
        for metric in metrics + [.retainedBytes] {
            var less = limits; less[metric] -= 1
            do { _ = try JSONPathEvaluator.evaluate(root, using: plan, limits: less); Issue.record("accepted \(metric)") }
            catch let failure as JSONFailure { #expect(failure.resource?.metric == metric) }
        }
    }

    @Test func pathTighterPlanPathAndFrameBudgets() throws {
        let root = try JSONParser().parse(#"{"a":{"b":1}}"#)
        let longKey = try JSONPathCompiler.compile("$.abc").result
        var limits = JSONLimits.balanced; limits[.keyBytes] = 2
        do { _ = try JSONPathEvaluator.evaluate(.null, using: longKey, limits: limits); Issue.record("unadmitted plan") }
        catch let failure as JSONFailure { #expect(failure.resource?.metric == .keyBytes) }
        let plan = try JSONPathCompiler.compile("$..b").result
        for (metric, bound) in [(JSONResourceMetric.pointerTokens, UInt64(1)), (.pointerBytes, 10), (.evaluationFrames, 2)] {
            var less = JSONLimits.balanced; less[metric] = bound
            do { _ = try JSONPathEvaluator.evaluate(root, using: plan, limits: less); Issue.record("accepted \(metric)") }
            catch let failure as JSONFailure { #expect(failure.resource?.metric == metric) }
        }
        #expect(try paths(root, "$..b") == ["$['a']['b']"])
    }

    @Test func pathDuplicateAmplificationFailsInsteadOfTruncating() throws {
        let root = try JSONParser().parse("[[0]]")
        let plan = try JSONPathCompiler.compile("$[0,0,0][0,0,0]").result
        let complete = try JSONPathEvaluator.evaluate(root, using: plan)
        #expect(complete.result.count == 9)
        #expect(complete.result.allSatisfy { $0.normalizedPath == "$[0][0]" })
        var limits = JSONLimits.balanced
        limits[.outputBytes] = complete.statistics[.outputBytes] - 1
        do {
            _ = try JSONPathEvaluator.evaluate(root, using: plan, limits: limits)
            Issue.record("truncated output reported as success")
        } catch let failure as JSONFailure { #expect(failure.resource?.metric == .outputBytes) }
    }

    @Test func pathCancelledAndConcurrentPlanReuse() async throws {
        let plan = try JSONPathCompiler.compile("$..a[*]").result
        let root = try JSONParser().parse(#"{"a":[1,2],"nested":{"a":[3]}}"#)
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
                        return report.result.map(\.normalizedPath) == expected.result.map(\.normalizedPath) && report.statistics == expected.statistics
                    }
                    var limits = JSONLimits.balanced; limits[.workUnits] = 1
                    do { _ = try JSONPathEvaluator.evaluate(root, using: plan, limits: limits); return false }
                    catch let failure as JSONFailure { return failure.resource?.metric == .workUnits }
                }
            }
            for try await success in group { #expect(success) }
        }
    }
}
