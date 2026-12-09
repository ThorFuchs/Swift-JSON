// SPDX-License-Identifier: Apache-2.0
import JSON
@testable import JSONRegexRuntime
import Testing

// A finite grammar oracle built from RFC 9485's class productions, not the
// runtime parser. The small alphabet has explicit syntax/semantic roles.
private struct ClassToken {
    let source: String
    let scalar: UInt32?
    let category: Bool
    init(_ source: String, _ scalar: UInt32? = nil, category: Bool = false) {
        self.source = source; self.scalar = scalar; self.category = category
    }
}

private func classGrammar(_ original: [ClassToken]) -> Bool {
    var tokens = original
    if tokens.first?.source == "^" { tokens.removeFirst() }
    guard !tokens.isEmpty else { return false }
    // Reachable boundaries of one CCE1 production (including a range).
    func ends(_ i: Int) -> [Int] {
        guard i < tokens.count else { return [] }
        if tokens[i].category { return [i + 1] }
        guard let lo = tokens[i].scalar else { return [] }
        var result = [i + 1]
        if i + 2 < tokens.count, tokens[i + 1].source == "-",
           let hi = tokens[i + 2].scalar, lo <= hi { result.append(i + 3) }
        return result
    }
    // The first production is a leading raw hyphen or CCE1. Additional
    // productions cannot be raw hyphens, except one optional final hyphen.
    var reached = Set(tokens.first?.source == "-" ? [1] : ends(0))
    for i in 1...tokens.count where reached.contains(i) {
        if i == tokens.count { return true }
        if i == tokens.count - 1, tokens[i].source == "-" { return true }
        reached.formUnion(ends(i))
    }
    return false
}

@Test func iRegexpClassGrammarMatchesIndependentFiniteOracle() throws {
    let alphabet = [ClassToken("a", 97), ClassToken("b", 98), ClassToken("^", 94),
        ClassToken(".", 46), ClassToken("-"), ClassToken(#"\-"#, 45), ClassToken("["),
        ClassToken(#"\["#, 91), ClassToken(#"\p{L}"#, category: true),
        ClassToken(#"\P{N}"#, category: true), ClassToken(#"\d"#)]
    var level: [[ClassToken]] = [[]]
    var observed = 0, accepted = 0, refused = 0
    for length in 0...3 {
        for tokens in level {
            let pattern = "[" + tokens.map(\.source).joined() + "]"
            let expected = classGrammar(tokens)
            var meter = try JSONWorkMeter(limits: .balanced, domain: .regex)
            var parser = RegexParser(); parser.iRegexp = true
            let actual: Bool
            do { _ = try parser.parse(pattern, meter: &meter); actual = true }
            catch RegexFailure.invalidPattern { actual = false }
            #expect(actual == expected, "grammar \(pattern.debugDescription)")
            observed += 1
            if expected { accepted += 1 } else { refused += 1 }
        }
        if length < 3 { level = level.flatMap { prefix in alphabet.map { prefix + [$0] } } }
    }
    #expect(observed == 1464)
    #expect(accepted == 764 && refused == 700 && accepted + refused == observed)
    print("IREGEXP_CLASS_ORACLE cases=\(observed) accepted=\(accepted) refused=\(refused)")
}

// A second independent oracle constructs the bounded language of each pattern
// by set concatenation, union, and repetition. It never parses or runs regex.
private func concatenate(_ left: Set<String>, _ right: Set<String>, max: Int) -> Set<String> {
    Set(left.flatMap { l in right.compactMap { r in l.count + r.count <= max ? l + r : nil } })
}

private func repeatLanguage(_ language: Set<String>, lower: Int, upper: Int, max: Int) -> Set<String> {
    var power: Set<String> = [""], result: Set<String> = []
    for n in 0...upper {
        if n >= lower { result.formUnion(power) }
        power = concatenate(power, language, max: max)
    }
    return result
}

@Test func iRegexpWholeAndSearchMatchIndependentFiniteLanguages() throws {
    let maxLength = 4
    var subjects = [""], level = [""]
    for _ in 1...maxLength { level = level.flatMap { [$0 + "a", $0 + "b"] }; subjects += level }
    let atoms: [(String, Set<String>)] = [("", [""]), ("a", ["a"]), ("b", ["b"]), ("[ab]", ["a", "b"]),
        ("[^a]", ["b"]), ("ab", ["ab"]), ("a|", ["a", ""]), ("a|ab", ["a", "ab"]),
        ("a|b", ["a", "b"]), ("aa|b|", ["aa", "b", ""]), ("()", [""])]
    // For strings <= 4, repetitions beyond maxLength + lower cannot add
    // observable words: extra consuming terms exceed the bound, empty ones
    // can pad the minimum. This is a finite language oracle, not VM behavior.
    let counts = [("?", 0, 1), ("*", 0, 4), ("+", 1, 5), ("{0,2}", 0, 2),
                  ("{2}", 2, 2), ("{1,3}", 1, 3), ("{2,}", 2, 6)]
    var patterns: [(String, Set<String>)] = atoms
    for (pattern, language) in atoms {
        for (suffix, lo, hi) in counts {
            let repeated = repeatLanguage(language, lower: lo, upper: hi, max: maxLength)
            patterns.append(("(" + pattern + ")" + suffix, repeated))
            patterns.append(("a(" + pattern + ")" + suffix + "b", concatenate(concatenate(["a"], repeated, max: maxLength), ["b"], max: maxLength)))
        }
    }
    var checks = 0
    for (pattern, language) in patterns {
        for subject in subjects {
            let expectedWhole = language.contains(subject)
            let chars = Array(subject)
            let expectedSearch = language.contains { word in
                let candidate = Array(word)
                guard candidate.count <= chars.count else { return false }
                return (0...(chars.count - candidate.count)).contains { start in
                    chars[start..<(start + candidate.count)].elementsEqual(candidate)
                }
            }
            for (entire, expected) in [(true, expectedWhole), (false, expectedSearch)] {
                var meter = try JSONWorkMeter(limits: .balanced, domain: .regex)
                let actual = try RegexCompiler.testIRegexp(pattern, subject: subject, entire: entire, meter: &meter)
                #expect(actual == expected, "\(pattern.debugDescription) / \(subject.debugDescription) entire=\(entire)")
                #expect(meter.used(.retainedBytes) == 0 && meter.used(.regexRetainedBytes) == 0)
                checks += 1
            }
        }
    }
    #expect(patterns.count == 165 && subjects.count == 31 && checks == 10230)
    print("IREGEXP_LANGUAGE_ORACLE patterns=\(patterns.count) subjects=\(subjects.count) checks=\(checks)")
}

@Test func iRegexpScalarEscapeAndQuantifierGrammarAudit() throws {
    func accepts(_ pattern: String) throws -> Bool {
        var meter = try JSONWorkMeter(limits: .balanced, domain: .regex)
        var parser = RegexParser(); parser.iRegexp = true
        do { _ = try parser.parse(pattern, meter: &meter); return true }
        catch RegexFailure.invalidPattern { return false }
    }
    let nonStandalone = Set("()*+?[]\\{}".unicodeScalars.map(\.value))
    let escaped = Set("()*+-.?[]\\^nrt{|}".unicodeScalars.map(\.value))
    for value in UInt32(0)...127 {
        let scalar = String(Unicode.Scalar(value)!)
        #expect(try accepts(scalar) == !nonStandalone.contains(value), "raw ASCII \(value)")
        #expect(try accepts("\\" + scalar) == escaped.contains(value), "escaped ASCII \(value)")
    }
    for value: UInt32 in [0x80, 0x7ff, 0x800, 0xd7ff, 0xe000, 0xffff, 0x10000, 0x10ffff] {
        let scalar = String(Unicode.Scalar(value)!)
        #expect(try accepts(scalar))
        var meter = try JSONWorkMeter(limits: .balanced, domain: .regex)
        #expect(try RegexCompiler.testIRegexp(scalar, subject: scalar, entire: true, meter: &meter))
    }
    for valid in ["a{0}", "a{000,000}", "a{0002,003}", "a{18446744073709551616,}",
                  "a{18446744073709551616,18446744073709551617}", "a{0,18446744073709551616}", "(a|){2}"] {
        #expect(try accepts(valid), "\(valid)")
    }
    for invalid in ["a{}", "a{,}", "a{,2}", "a{1, 2}", "a{+1}", "a{-1}", "a{2,1}",
                    "a{18446744073709551617,18446744073709551616}", "a{2,3}?", "a{1}{1}"] {
        #expect(try !accepts(invalid), "\(invalid)")
    }
    var limits = JSONLimits.balanced; limits[.regexSearchWorkUnits] = 1000
    var meter = try JSONWorkMeter(limits: limits, domain: .regex)
    // Mathematically nullable but a huge mandatory iteration count cannot
    // be implemented by unbounded work or misreported as a logical false.
    do {
        _ = try RegexCompiler.testIRegexp("(){18446744073709551616}", subject: "", entire: true, meter: &meter)
        Issue.record("huge mandatory nullable repetition escaped its work cap")
    } catch let failure as JSONFailure { #expect(failure.resource?.metric == .regexSearchWorkUnits) }
}
