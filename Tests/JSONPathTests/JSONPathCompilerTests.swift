// SPDX-License-Identifier: Apache-2.0
import JSON
@testable import JSONPath
import Testing

private func selectors(_ source: String) throws -> [JSONPathSelector] {
    try JSONPathCompiler.compile(source).result.segments.flatMap(\.selectors)
}

@Suite struct JSONPathCompilerCases {
    @Test func rootAndSegmentWhitespace() throws {
        #expect(try JSONPathCompiler.compile("$").result.segments.isEmpty)
        #expect(try selectors("$ \n.foo \t[ 0 ]") == [.name("foo"), .index(0)])
        for invalid in ["", "@", " $", "$ ", "$. foo", "$.[0]", "$.. [0]"] {
            #expect(throws: JSONPathSyntaxFailure.self) { _ = try JSONPathCompiler.compile(invalid) }
        }
    }

    @Test func namesKeepExactScalarIdentityAndQuoteSemantics() throws {
        #expect(try selectors("$.café.cafe\u{301}") == [.name(JSONKey("café")), .name(JSONKey("cafe\u{301}"))])
        #expect(try selectors(#"$['a\'b',"a\"b",'a"b',"a'b",'\uD83D\uDE00']"#) ==
            [.name("a'b"), .name("a\"b"), .name("a\"b"), .name("a'b"), .name("😀")])
        #expect(try selectors(#"$['\b\f\n\r\t\/\\','\u0000','']"#) ==
            [.name(JSONKey("\u{8}\u{c}\n\r\t/\\")), .name(JSONKey("\u{0}")), .name("")])
        for invalid in [#"$['\"']"#, #"$["\'"]"#, #"$['\uD800']"#, #"$['\uDC00']"#,
                        #"$['\uD800\u0041']"#, #"$['\u00XZ']"#, "$['\n']", "$.1"] {
            #expect(throws: JSONPathSyntaxFailure.self) { _ = try JSONPathCompiler.compile(invalid) }
        }
    }

    @Test func indicesAreExactAndArchitectureIndependent() throws {
        #expect(try selectors("$[0,-1,9007199254740991,-9007199254740991]") ==
            [.index(0), .index(-1), .index(9_007_199_254_740_991), .index(-9_007_199_254_740_991)])
        for invalid in ["$[-0]", "$[01]", "$[-01]", "$[+1]", "$[1.0]", "$[1e1]"] {
            #expect(throws: JSONPathSyntaxFailure.self) { _ = try JSONPathCompiler.compile(invalid) }
        }
        for invalid in ["$[9007199254740992]", "$[-9007199254740992]", "$[999999999999999999999]"] {
            do { _ = try JSONPathCompiler.compile(invalid); Issue.record("accepted out-of-range index") }
            catch let failure as JSONPathSyntaxFailure { #expect(failure.reason == .integerOutOfRange) }
        }
    }

    @Test func slicesKeepOmittedBoundsAndExplicitZeroStep() throws {
        #expect(try selectors("$[:, 1 : -2 : -1, ::0, 3:, :4, ::-2]") == [
            .slice(start: nil, end: nil, step: nil), .slice(start: 1, end: -2, step: -1),
            .slice(start: nil, end: nil, step: 0), .slice(start: 3, end: nil, step: nil),
            .slice(start: nil, end: 4, step: nil), .slice(start: nil, end: nil, step: -2)])
        #expect(throws: JSONPathSyntaxFailure.self) { _ = try JSONPathCompiler.compile("$[:::]") }
    }

    @Test func segmentKindsAndRepeatedSelectorsAreNotCollapsed() throws {
        let plan = try JSONPathCompiler.compile("$..items[0,0,'0',*]..*").result
        #expect(plan.segments.map(\.descendant) == [true, false, true])
        #expect(plan.segments.map(\.selectors) == [[.name("items")], [.index(0), .index(0), .name("0"), .wildcard], [.wildcard]])
        #expect(try selectors("$..['a','b']") == [.name("a"), .name("b")])
        for invalid in ["$..", "$[]", "$[0,]", "$[,0]", "$[0 1]", "$[0", "$.a#"] {
            #expect(throws: JSONPathSyntaxFailure.self) { _ = try JSONPathCompiler.compile(invalid) }
        }
    }

    @Test func nestedFilterPreservesLexicalQueryPlan() throws {
        let plan = try JSONPathCompiler.compile("$.items[?@.children[?@.name]]").result
        let inner = JSONPathQuery(root: false, segments: [.init(descendant: false, selectors: [.name("name")])], singular: true)
        let outer = JSONPathQuery(root: false, segments: [
            .init(descendant: false, selectors: [.name("children")]),
            .init(descendant: false, selectors: [.filter(.exists(inner))])
        ], singular: false)
        #expect(plan.segments == [
            .init(descendant: false, selectors: [.name("items")]),
            .init(descendant: false, selectors: [.filter(.exists(outer))])
        ])
        #expect(throws: JSONPathSyntaxFailure.self) {
            _ = try JSONPathCompiler.compile("$.items[?@.children[?@.name]")
        }
    }

    @Test func sourceWorkAndPlanLimitsAreInclusive() throws {
        let query = "$['é',0]"
        let report = try JSONPathCompiler.compile(query)
        var limits = JSONLimits.balanced
        limits[.inputBytes] = UInt64(query.utf8.count)
        limits[.compileWorkUnits] = report.statistics[.compileWorkUnits]
        limits[.compiledPlanBytes] = report.statistics[.compiledPlanBytes]
        limits[.retainedBytes] = report.statistics.peakLogicalRetainedBytes
        #expect(try JSONPathCompiler.compile(query, limits: limits).result == report.result)
        for metric in [JSONResourceMetric.inputBytes, .compileWorkUnits, .compiledPlanBytes, .retainedBytes] {
            var smaller = limits; smaller[metric] -= 1
            do { _ = try JSONPathCompiler.compile(query, limits: smaller); Issue.record("capacity accepted") }
            catch let error as JSONFailure { #expect(error.resource?.metric == metric) }
        }
        var keys = JSONLimits.balanced; keys[.keyBytes] = 1
        #expect(throws: JSONFailure.self) { _ = try JSONPathCompiler.compile("$['é']", limits: keys) }
        keys[.keyBytes] = 2; keys[.aggregateTextBytes] = 3
        #expect(throws: JSONFailure.self) { _ = try JSONPathCompiler.compile("$['é','é']", limits: keys) }
    }

    @Test func cancelledCompilationDoesNotPublishPlan() async throws {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try JSONPathCompiler.compile("$..name")
        }
        await #expect(throws: CancellationError.self) { _ = try await task.value }
        #expect(try selectors("$.name") == [.name("name")])
        var invalid = JSONLimits.balanced; invalid[.cancellationQuantum] = 0
        #expect(throws: JSONFailure(.configuration, code: .invalidLimits)) {
            _ = try JSONPathCompiler.compile("$", limits: invalid)
        }
    }
}
