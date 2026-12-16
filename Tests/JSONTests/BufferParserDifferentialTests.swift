// SPDX-License-Identifier: Apache-2.0
import Testing
@testable import JSON

/// Deterministic SplitMix64, so every run checks the same inputs.
private struct SplitMix {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func below(_ n: Int) -> Int { Int(next() % UInt64(n)) }
    mutating func pick<T>(_ items: [T]) -> T { items[below(items.count)] }
}

private let stringPieces: [String] = [
    "a", "key", "ü", "€", "𝄞", "\\n", "\\\"", "\\\\", "\\/", "\\u0041", "\\u00e9", "\\ud834\\udd1e",
    "\\ud834", "\\udd1e", "\\ud834x", "\\x", "\\u12G4", "", "  ", "abcdefghij"
]
private let numberPieces: [String] = [
    "0", "-0", "1", "-12", "3.25", "1e5", "1E-7", "-0.0e+3", "12345678901234567890123", "01", "1.", "-", "1e", ".5",
    "1.2.3", "--1", "1e+", "9007199254740993", "1e400"
]

private func value(_ rng: inout SplitMix, depth: Int) -> String {
    switch depth > 4 ? rng.below(4) : rng.below(7) {
    case 0: return "\"" + (0..<rng.below(4)).map { _ in rng.pick(stringPieces) }.joined() + "\""
    case 1: return rng.pick(numberPieces)
    case 2: return rng.pick(["true", "false", "null", "tru", "nul", "falsey"])
    case 3: return rng.pick(["[]", "{}", " ", ""])
    case 4, 5:
        let items = (0..<rng.below(5)).map { _ in value(&rng, depth: depth + 1) }
        return "[" + items.joined(separator: rng.pick([",", ", ", " ,", ",,"])) + "]"
    default:
        let members = (0..<rng.below(5)).map { _ -> String in
            let key = "\"" + rng.pick(["a", "b", "a", "k\\u0041", "kA", "ü", "", "\\ud834\\udd1e"]) + "\""
            return key + rng.pick([":", " : ", ""]) + value(&rng, depth: depth + 1)
        }
        return "{" + members.joined(separator: rng.pick([",", " , "])) + "}"
    }
}

private func mutate(_ text: String, _ rng: inout SplitMix) -> [UInt8] {
    var bytes = Array(text.utf8)
    let noise: [UInt8] = [0x80, 0xBF, 0xC0, 0xC2, 0xE0, 0xED, 0xF0, 0xF4, 0xF5, 0xFF, 0x01, 0x1F, 34, 92, 125, 93, 44, 58, 32, 48, 117]
    for _ in 0..<rng.below(3) {
        switch rng.below(4) {
        case 0 where !bytes.isEmpty: bytes.remove(at: rng.below(bytes.count))
        case 1: bytes.insert(rng.pick(noise), at: rng.below(bytes.count + 1))
        case 2 where !bytes.isEmpty: bytes[rng.below(bytes.count)] = rng.pick(noise)
        case 3 where !bytes.isEmpty: bytes.removeLast(rng.below(min(bytes.count, 4)) + 1)
        default: break
        }
    }
    return bytes
}

private enum Outcome: Equatable {
    case value([UInt8])
    case failure(JSONFailure)
    case other(String)
}

private func outcome(_ limits: JSONLimits, _ body: (inout JSONWorkMeter) throws -> JSON) -> Outcome {
    do {
        var meter = try JSONWorkMeter(limits: limits, domain: .parsing)
        let value = try body(&meter)
        return .value(Array(try JSONWriter().write(value)))
    } catch let failure as JSONFailure {
        return .failure(failure)
    } catch { return .other("\(error)") }
}

@Test func bufferParserMatchesTokenMachineResultsAndFailures() throws {
    var rng = SplitMix(state: 0x5EED_1_15)
    // Ceilings checked byte by byte must fail at the same byte with the same
    // attempted usage. Work and retained-byte totals are allowed to differ, so
    // they keep their default ceilings.
    let tight: [JSONResourceMetric] = [.stringBytes, .keyBytes, .aggregateTextBytes, .numberTokenBytes,
                                       .maxDepth, .arrayItems, .objectMembers, .nodes, .inputBytes]
    var checked = 0, failures = 0
    for case_ in 0..<20_000 {
        let text = value(&rng, depth: 0)
        let bytes = rng.below(3) == 0 ? mutate(text, &rng) : Array((rng.pick(["", " ", "\n"]) + text + rng.pick(["", " ", " 1", "x"])).utf8)
        var limits = JSONLimits.balanced
        if case_ % 3 == 0 {
            for _ in 0...rng.below(2) {
                let metric = rng.pick(tight)
                limits[metric] = UInt64(rng.below(metric == .maxDepth ? 4 : 12))
            }
            guard (try? limits.validate()) != nil else { continue }
        }
        let parser = JSONParser(options: .init(limits: limits))
        let expected = outcome(limits) { try parser.parseWithTokenMachine(bytes, meter: &$0) }
        let actual = outcome(limits) { try parser.parse(bytes, meter: &$0) }
        #expect(actual == expected, "input \(bytes) limits \(case_ % 3 == 0)")
        if case .failure = expected { failures += 1 }
        checked += 1
        if actual != expected { break }
    }
    // The corpus must exercise both successes and failures.
    #expect(failures > checked / 5 && failures < checked * 4 / 5, "\(failures) of \(checked)")
}

// The per-byte number parser before bulk charging, kept as the reference.
private func referenceNumberParse(_ bytes: [UInt8], meter: inout JSONWorkMeter) throws -> JSONNumber {
        var input: [UInt8] = []
        for byte in bytes {
            try meter.work(subsystem: .numericWorkUnits)
            try meter.require(.numberTokenBytes, UInt64(input.count) + 1)
            try meter.retain(1); input.append(byte)
        }
        var index = 0
        func invalid() -> JSONFailure { .init(.syntax, code: .invalidNumber) }
        guard !input.isEmpty else { throw invalid() }
        let negative = input[0] == 45
        if negative { index += 1 }
        guard index < input.count else { throw invalid() }
        var digits: [UInt8] = []
        func appendDigit(_ byte: UInt8, meter: inout JSONWorkMeter) throws {
            try meter.work(subsystem: .numericWorkUnits)
            try meter.require(.numberDigits, UInt64(digits.count) + 1)
            try meter.retain(1); digits.append(byte - 48)
        }
        if input[index] == 48 {
            try appendDigit(48, meter: &meter); index += 1
        } else {
            guard (49...57).contains(input[index]) else { throw invalid() }
            while index < input.count && (48...57).contains(input[index]) {
                try appendDigit(input[index], meter: &meter); index += 1
            }
        }
        var fractional: Int64 = 0
        if index < input.count && input[index] == 46 {
            index += 1
            let start = index
            while index < input.count && (48...57).contains(input[index]) {
                try appendDigit(input[index], meter: &meter); fractional += 1; index += 1
            }
            guard index > start else { throw invalid() }
        }
        var exponent: Int64 = 0
        if index < input.count && (input[index] == 101 || input[index] == 69) {
            index += 1
            var minus = false
            if index < input.count && (input[index] == 43 || input[index] == 45) {
                minus = input[index] == 45; index += 1
            }
            let start = index
            var magnitude: UInt64 = 0
            while index < input.count && (48...57).contains(input[index]) {
                try meter.work(subsystem: .numericWorkUnits)
                let (scaled, overflow) = magnitude.multipliedReportingOverflow(by: 10)
                guard !overflow else { throw JSONFailure(.resource, code: .counterOverflow,
                    resource: .init(domain: meter.domain, metric: .absoluteExponent,
                        limit: meter.limits[.absoluteExponent], attemptedUsage: nil, overflow: true)) }
                magnitude = try meter.adding(.absoluteExponent, scaled, UInt64(input[index] - 48))
                index += 1
            }
            guard index > start else { throw invalid() }
            exponent = minus ? -Int64(magnitude) : Int64(magnitude)
        }
        guard index == input.count else { throw invalid() }
        let (adjusted, exponentOverflow) = exponent.subtractingReportingOverflow(fractional)
        guard !exponentOverflow else { throw JSONFailure(.resource, code: .counterOverflow,
            resource: .init(domain: meter.domain, metric: .absoluteExponent, limit: meter.limits[.absoluteExponent], attemptedUsage: nil, overflow: true)) }
        exponent = adjusted
        try meter.require(.absoluteExponent, exponent.magnitude)
        var first = 0
        while first < digits.count && digits[first] == 0 { try meter.work(subsystem: .numericWorkUnits); first += 1 }
        let components: DecimalComponents
        if first == digits.count { try meter.retain(1); components = .init(negative: false, digits: [0], exponent: 0) }
        else {
            var end = digits.count
            while end > first + 1 && digits[end - 1] == 0 {
                try meter.work(subsystem: .numericWorkUnits); end -= 1
                let (next, overflow) = exponent.addingReportingOverflow(1)
                guard !overflow else { throw invalid() }; exponent = next
            }
            try meter.require(.absoluteExponent, exponent.magnitude)
            var normalized: [UInt8] = []
            for digit in digits[first..<end] { try meter.work(subsystem: .numericWorkUnits); try meter.retain(1); normalized.append(digit) }
            components = .init(negative: negative, digits: normalized, exponent: exponent)
        }
        for _ in input { try meter.work(subsystem: .numericWorkUnits); try meter.retain(1) }
        let lexeme = String(decoding: input, as: UTF8.self)
        try meter.release(UInt64(input.count) + UInt64(digits.count))
        return JSONNumber(components: components, lexeme: lexeme)
    }

@Test func bulkChargedNumberParsingMatchesPerByteReference() throws {
    var rng = SplitMix(state: 0xD1_61_75)
    let alphabet = Array("0123456789-+.eE".utf8) + [48, 48, 48, 49]
    let metrics: [JSONResourceMetric] = [.numberTokenBytes, .numberDigits, .absoluteExponent, .retainedBytes]
    for case_ in 0..<20_000 {
        let bytes: [UInt8] = rng.below(2) == 0
            ? Array(rng.pick(numberPieces).utf8) + (0..<rng.below(3)).map { _ in rng.pick(Array("0".utf8)) }
            : (0..<rng.below(14)).map { _ in rng.pick(alphabet) }
        var limits = JSONLimits.balanced
        if case_ % 2 == 0 {
            for _ in 0...rng.below(2) { let metric = rng.pick(metrics); limits[metric] = UInt64(rng.below(metric == .retainedBytes ? 40 : 12)) }
            guard (try? limits.validate()) != nil else { continue }
        }
        func run(_ body: (inout JSONWorkMeter) throws -> JSONNumber) -> String {
            do {
                var meter = try JSONWorkMeter(limits: limits, domain: .core)
                let number = try body(&meter)
                return "\(number.components.negative) \(number.components.digits) \(number.components.exponent) \(number.originalLexeme ?? "") \(meter.used(.retainedBytes))"
            } catch { return "\(error)" }
        }
        let expected = run { try referenceNumberParse(bytes, meter: &$0) }
        let actual = run { try JSONNumber.parse(bytes, meter: &$0) }
        #expect(actual == expected, "\(String(decoding: bytes, as: UTF8.self))")
        if actual != expected { break }
    }
}

/// Replaces some parsed numbers by constructed ones (no lexeme), which the writer
/// formats differently from preserved lexemes.
private func strippingLexemes(_ value: JSON, _ rng: inout SplitMix) -> JSON {
    switch value {
    case .number(let number) where rng.below(2) == 0: return .number(JSONNumber(components: number.components))
    case .array(let values): return .array(values.map { strippingLexemes($0, &rng) })
    case .object(let object):
        return .object(JSONObject(admitted: object.members.map { JSONMember($0.key, value: strippingLexemes($0.value, &rng)) }, index: object.exactIndex))
    default: return value
    }
}

@Test func bufferWriterMatchesCursorBytesAndFailures() throws {
    var rng = SplitMix(state: 0x00_57_21_7E)
    var written = 0
    for case_ in 0..<8_000 {
        guard let parsed = try? JSONParser().parse(Array(value(&rng, depth: 0).utf8)) else { continue }
        let json = strippingLexemes(parsed, &rng)
        var options = JSONWritingOptions(indentation: rng.pick([nil, nil, 0, 2, 4, 8]),
                                         keyOrder: rng.pick([.insertion, .scalar]),
                                         numberStyle: rng.pick([.normalized, .preserved]),
                                         indentationUnit: rng.pick([.spaces, .tabs]))
        options.writesPlainConstructedIntegers = rng.below(2) == 0
        if case_ % 3 == 0 { options.limits[.outputBytes] = UInt64(rng.below(120)) }
        let writer = JSONWriter(options: options)
        func run(_ body: (inout JSONWorkMeter) throws -> [UInt8]) -> String {
            do {
                var meter = try JSONWorkMeter(limits: options.limits, domain: .writing)
                return String(decoding: try body(&meter), as: UTF8.self)
            } catch { return "\(error)" }
        }
        let expected = run { try writer.writeWithCursor(json, meter: &$0) }
        let actual = run { try writer.write(json, meter: &$0) }
        #expect(actual == expected)
        if actual != expected { break }
        written += 1
    }
    #expect(written > 3_000)
}
