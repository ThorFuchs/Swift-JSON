// SPDX-License-Identifier: Apache-2.0
import JSON
@testable import JSONRegexRuntime
import Testing

@Test func iRegexpRetiresOnlyLocalLiveStorageAndPreservesCumulativeWork() throws {
    var meter = try JSONWorkMeter(limits: .balanced, domain: .core)
    try meter.retain(64)
    var previous = meter.used(.workUnits)
    for (pattern, expected) in [("[", false), ("(a|ab)", true), ("(?=a)", false), ("x", false)] {
        #expect(try RegexCompiler.testIRegexp(pattern, subject: "ab", entire: true, meter: &meter) == expected)
        #expect(meter.used(.retainedBytes) == 64 && meter.used(.regexRetainedBytes) == 0)
        #expect(meter.used(.workUnits) > previous)
        previous = meter.used(.workUnits)
    }
    #expect(meter.used(.aggregateRegexPatternBytes) == UInt64("[(a|ab)(?=a)x".utf8.count))
    try meter.release(64)
}

@Test func iRegexpGroupingNeedsNoCapturesAndLegacyGrammarIsIndependent() throws {
    var limits = JSONLimits.balanced; limits[.regexCaptureGroups] = 0
    var iRegexp = try JSONWorkMeter(limits: limits, domain: .regex)
    #expect(try RegexCompiler.testIRegexp("(a|ab)", subject: "ab", entire: true, meter: &iRegexp))
    var legacy = try JSONWorkMeter(limits: .balanced, domain: .regex)
    let captures = try RegexCompiler.compile(#"^(a)\1$"#, meter: &legacy)
    #expect(captures.captureCount == 1)
    #expect(try captures.search("aa", meter: &legacy))
    let dot = try RegexCompiler.compile(".", meter: &legacy)
    #expect(try !dot.search("\u{2028}", meter: &legacy))
    #expect(try RegexCompiler.testIRegexp(".", subject: "\u{2028}", entire: true, meter: &iRegexp))
    let anchors = try RegexCompiler.compile("^a$", meter: &legacy)
    #expect(try anchors.search("a", meter: &legacy))
    #expect(try !RegexCompiler.testIRegexp("^a$", subject: "a", entire: true, meter: &iRegexp))
}

@Test func iRegexpCheckingParserRejectsForeignGrammarIndependentlyOfSubject() throws {
    let invalid = ["(?=a)a", "(?!b)a", "(?:a)", "(?<x>a)", #"(a)\1"#, #"\d"#, #"\w"#, #"\s"#, #"\D"#,
        #"\u0061"#, #"\x61"#, #"\a"#, #"\b"#, #"\f"#, #"\$"#, #"\/"#, #"\p{Letter}"#, #"\p{IsBasicLatin}"#,
        #"\p{Script=Latin}"#, #"\p{L&}"#, #"\p{Cs}"#, #"\p{lu}"#, #"\p{}"#, "[]", "[^]", "[a-b-c]", "[a--]",
        "[[a]]", "[a-z-[b]]", #"[a-\p{L}]"#, "[z-a]", "a*?", "a+?", "a??", "a{1,2}?", "a**",
        "a{2,1}", "a{,2}", "a{1", "(", "a)", "\\", "[a"]
    #expect(invalid.count == 43)
    for pattern in invalid {
        var meter = try JSONWorkMeter(limits: .balanced, domain: .regex)
        var parser = RegexParser(); parser.iRegexp = true
        do { _ = try parser.parse(pattern, meter: &meter); Issue.record("accepted foreign grammar: \(pattern)") }
        catch RegexFailure.invalidPattern { }
    }
}

@Test func iRegexpActiveSearchCancellationIsAnOperationalError() async throws {
    let task = Task.detached { () throws -> UInt64 in
        var meter = try JSONWorkMeter(limits: .offline, domain: .core)
        meter.checkpointObserver = { work in
            if work >= 4096 { withUnsafeCurrentTask { $0?.cancel() } }
        }
        do {
            _ = try RegexCompiler.testIRegexp("(a|aa)+b", subject: String(repeating: "a", count: 300) + "!", entire: true, meter: &meter)
            return 0
        } catch let cancellation as JSONFailure where cancellation.isCancellation {
            return meter.used(.regexSearchWorkUnits)
        }
    }
    #expect(try await task.value > 1024)
}
