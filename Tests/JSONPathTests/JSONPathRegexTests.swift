// SPDX-License-Identifier: Apache-2.0
import JSON
@testable import JSONPath
import Testing

private func regexPlan(_ function: String) throws -> JSONPathPlan {
    try JSONPathCompiler.compile("$[?\(function)(@[0],@[1])]").result
}

private func regexInput(_ subject: String, _ pattern: String) -> JSON {
    .array([.array([.string(subject), .string(pattern)])])
}

private func regexResult(_ subject: String, _ pattern: String, using plan: JSONPathPlan) throws -> Bool {
    try !JSONPathEvaluator.evaluate(regexInput(subject, pattern), using: plan).result.isEmpty
}

@Suite struct JSONPathRegexCases {
    @Test func regexFullMatchSearchAndAlternativeRetry() throws {
        let match = try regexPlan("match"), search = try regexPlan("search")
        let cases: [(String, String, Bool, Bool)] = [
            ("abc", "b", false, true), ("abc", "abc", true, true), ("abc", "a|abc", true, true),
            ("ab", "(a|ab)", true, true), ("ab", "ab|a", true, true), ("ab", "a|b", false, true),
            ("", "", true, true), ("x", "", false, true), ("", "a*", true, true),
            ("", "a+", false, false), ("ab", "a|", false, true), ("", "a|", true, true),
            ("aaab", "(a|aa){1,3}b", true, true), ("xaaaabx", "a{2,4}b", false, true),
            ("aaaaa", "a{2,4}", false, true), ("aaa", "a{02,003}", true, true)
        ]
        for (subject, pattern, whole, part) in cases {
            #expect(try regexResult(subject, pattern, using: match) == whole, "match \(pattern) / \(subject)")
            #expect(try regexResult(subject, pattern, using: search) == part, "search \(pattern) / \(subject)")
        }
    }

    @Test func regexDialectLiteralsDotAndScalarIdentity() throws {
        let match = try regexPlan("match"), search = try regexPlan("search")
        for (subject, pattern, expected) in [("^a$", "^a$", true), ("a", "^a$", false), ("$$", "$+", true),
            ("^^", "^+", true), ("\u{2028}", ".", true), ("\u{2029}", ".", true), ("\n", ".", false),
            ("\r", ".", false), ("\u{0}", ".", true), ("😀", ".", true), ("e\u{301}", ".", false),
            ("e\u{301}", "..", true), ("é", "e\u{301}", false), ("\n\r\t", #"\n\r\t"#, true),
            ("[](){}?*+.^|\\-", #"\[\]\(\)\{\}\?\*\+\.\^\|\\\-"#, true)] {
            #expect(try regexResult(subject, pattern, using: match) == expected, "\(pattern)")
        }
        #expect(try regexResult("\n😀\r", ".", using: search))
        #expect(try !regexResult("\n\r", ".", using: search))
    }

    @Test func regexCharacterClassesAndRanges() throws {
        let match = try regexPlan("match")
        for (subject, pattern, expected) in [("-", "[-a-z]", true), ("-", "[a-z-]", true), ("-", "[--]", true),
            ("-", "[-]", true), ("b", "[a-c]", true), ("A", "[^a-z]", true), ("b", "[^a-z]", false),
            ("^", "[a^]", true), ("^", "[^^]", false), ("x", "[^^]", true), ("[", #"[\[]"#, true),
            ("]", #"[\]]"#, true), ("-", #"[\-a]"#, true), ("😀", "[😀-🙏]", true), ("a", "[😀-🙏]", false),
            ("\n", #"[\n\r]"#, true), (".", "[.]", true), ("b", #"[\p{L}0-9]"#, true), ("٣", #"[\p{L}\p{Nd}]"#, true)] {
            #expect(try regexResult(subject, pattern, using: match) == expected, "\(pattern)")
        }
    }

    @Test func regexAllRFCGeneralCategoriesAndComplements() throws {
        let match = try regexPlan("match")
        let cases = [("L", "中"), ("Lu", "A"), ("Ll", "a"), ("Lt", "ǅ"), ("Lm", "ʰ"), ("Lo", "中"),
            ("M", "\u{301}"), ("Mc", "\u{903}"), ("Me", "\u{20dd}"), ("Mn", "\u{301}"),
            ("N", "٣"), ("Nd", "٣"), ("Nl", "Ⅳ"), ("No", "²"), ("P", "!"), ("Pc", "_"), ("Pd", "-"),
            ("Pe", ")"), ("Pf", "»"), ("Pi", "«"), ("Po", "!"), ("Ps", "("),
            ("Z", " "), ("Zl", "\u{2028}"), ("Zp", "\u{2029}"), ("Zs", " "),
            ("S", "😀"), ("Sc", "$"), ("Sk", "^"), ("Sm", "+"), ("So", "😀"),
            ("C", "\u{0}"), ("Cc", "\u{0}"), ("Cf", "\u{200d}"), ("Cn", "\u{378}"), ("Co", "\u{e000}")]
        #expect(cases.count == 36)
        for (category, scalar) in cases {
            let negative = category.hasPrefix("L") ? "0" : "A"
            #expect(try regexResult(scalar, "\\p{\(category)}", using: match), "\(category)")
            #expect(try !regexResult(scalar, "\\P{\(category)}", using: match), "\(category)")
            #expect(try !regexResult(negative, "\\p{\(category)}", using: match), "\(category)")
            #expect(try regexResult(negative, "[\\P{\(category)}]", using: match), "\(category)")
        }
    }

    @Test func regexRejectsForeignGrammarAsLogicalFalse() throws {
        let match = try regexPlan("match"), search = try regexPlan("search")
        let invalid = ["(?=a)a", "(?!b)a", "(?:a)", "(?<x>a)", #"(a)\1"#, #"\d"#, #"\w"#, #"\s"#, #"\D"#,
            #"\u0061"#, #"\x61"#, #"\a"#, #"\b"#, #"\f"#, #"\$"#, #"\/"#, #"\p{Letter}"#, #"\p{IsBasicLatin}"#,
            #"\p{Script=Latin}"#, #"\p{L&}"#, #"\p{Cs}"#, #"\p{lu}"#, #"\p{}"#, "[]", "[^]", "[a-b-c]", "[a--]",
            "[[a]]", "[a-z-[b]]", #"[a-\p{L}]"#, "[z-a]", "a*?", "a+?", "a??", "a{1,2}?", "a**",
            "a{2,1}", "a{,2}", "a{1", "(", "a)", "\\", "[a"]
        for pattern in invalid {
            #expect(try !regexResult("a", pattern, using: match), "\(pattern)")
            #expect(try !regexResult("a", pattern, using: search), "\(pattern)")
        }
        let root = try JSONParser().parse(#"[["a","["],["a","a"],["a",null],[null,"a"],[1,"1"],["a"],[],["a",""]]"#)
        let negated = try JSONPathCompiler.compile("$[?!match(@[0],@[1])]").result
        #expect(try JSONPathEvaluator.evaluate(root, using: negated).result.map(\.normalizedPath) == ["$[0]","$[2]","$[3]","$[4]","$[5]","$[6]","$[7]"])
        // Invalid literal regex syntax is evaluated as false, not a query syntax error.
        let literal = try JSONPathCompiler.compile("$[?!search(@,'[')]").result
        #expect(try JSONPathEvaluator.evaluate(.array([.string("a")]), using: literal).result.count == 1)
    }

    @Test func regexTypedFunctionsAndNestedRootBinding() throws {
        let root = try JSONParser().parse(#"{"pattern":"[a-z]+","groups":[{"names":["abc","X"],"enabled":true},{"names":["X"],"enabled":true},{"names":["abc"],"enabled":false}]}"#)
        let query = "$.groups[?@.names[?match(@,$.pattern)] && @.enabled == true].names[?search(@,'b')]"
        let plan = try JSONPathCompiler.compile(query).result
        #expect(try JSONPathEvaluator.evaluate(root, using: plan).result.map(\.normalizedPath) == ["$['groups'][0]['names'][0]"])
        let single = try JSONPathCompiler.compile("$[?match(value(@[*]),'a')]").result
        let input = try JSONParser().parse(#"[["a"],["a","a"],[],["ab"]]"#)
        #expect(try JSONPathEvaluator.evaluate(input, using: single).result.map(\.normalizedPath) == ["$[0]"])
        for query in ["$[?search(@,'x') != false]", "$[?match(@,search(@,'x'))]", "$[?1 == match(@,'x')]",
                      "$[?search(@[*],'x')]", "$[?match(@,@[*])]", "$[?match(@,'x','y')]", "$[?search ()]", "$[?match(,'x')]",
                      "$[?length(match(@,'x')) == 1]", "$[?count(match(@,'x')) == 1]"] {
            #expect(throws: JSONPathSyntaxFailure.self) { _ = try JSONPathCompiler.compile(query) }
        }
    }

    @Test func regexCumulativeBudgetsAndFailuresNeverBecomeFalse() throws {
        let plan = try JSONPathCompiler.compile("$[?!search(@[0],@[1])]").result
        let root = try JSONParser().parse(#"[["abc","d"],["a","["],["abc","d"],["abc","a"]]"#)
        let report = try JSONPathEvaluator.evaluate(root, using: plan)
        #expect(report.result.map(\.normalizedPath) == ["$[0]","$[1]","$[2]"])
        let metrics: [JSONResourceMetric] = [.workUnits, .regexCompileWorkUnits, .aggregateRegexPatternBytes, .aggregateRegexWorkUnits, .regexProgramInstructions]
        var limits = JSONLimits.balanced
        for metric in metrics { limits[metric] = report.statistics[metric] }
        limits[.retainedBytes] = report.statistics.peakLogicalRetainedBytes
        #expect(try JSONPathEvaluator.evaluate(root, using: plan, limits: limits).statistics == report.statistics)
        for metric in metrics + [.retainedBytes] {
            var smaller = limits; smaller[metric] -= 1
            do { _ = try JSONPathEvaluator.evaluate(root, using: plan, limits: smaller); Issue.record("suppressed \(metric)") }
            catch let failure as JSONFailure { #expect(failure.resource?.metric == metric) }
        }
        let input = regexInput("aaaaaaa!", "(a|aa)+b")
        for (metric, bound) in [(JSONResourceMetric.regexSearchWorkUnits, UInt64(5)), (.regexPatternBytes, 2), (.regexRetainedBytes, 1)] {
            var less = JSONLimits.balanced; less[metric] = bound
            do { _ = try JSONPathEvaluator.evaluate(input, using: plan, limits: less); Issue.record("suppressed \(metric)") }
            catch let failure as JSONFailure { #expect(failure.resource?.metric == metric) }
        }
    }

    @Test func regexCancellationAndIndependentConcurrentPlans() async throws {
        let plan = try regexPlan("match")
        let root = regexInput("abc", "[a-z]+")
        let reference = try JSONPathEvaluator.evaluate(root, using: plan)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try JSONPathEvaluator.evaluate(root, using: plan)
        }
        await #expect(throws: CancellationError.self) { _ = try await task.value }
        try await withThrowingTaskGroup(of: Bool.self) { group in
            for i in 0..<8 {
                group.addTask {
                    if i % 2 == 0 {
                        let actual = try JSONPathEvaluator.evaluate(root, using: plan)
                        return actual.result.count == 1 && actual.statistics == reference.statistics
                    }
                    var limits = JSONLimits.balanced; limits[.regexCompileWorkUnits] = 1
                    do { _ = try JSONPathEvaluator.evaluate(root, using: plan, limits: limits); return false }
                    catch let failure as JSONFailure { return failure.resource?.metric == .regexCompileWorkUnits }
                }
            }
            for try await valid in group { #expect(valid) }
        }
    }
}
