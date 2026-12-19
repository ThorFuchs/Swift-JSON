// SPDX-License-Identifier: Apache-2.0
import Testing
import Foundation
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
        let shape = rng.below(5)
        let bytes: [UInt8] = shape < 2
            ? Array(rng.pick(numberPieces).utf8) + (0..<rng.below(3)).map { _ in rng.pick(Array("0".utf8)) }
            : shape < 4 ? (0..<rng.below(14)).map { _ in rng.pick(alphabet) }
            : Array((rng.below(2) == 0 ? Double(bitPattern: rng.next()).description
                     : Float(bitPattern: UInt32(truncatingIfNeeded: rng.next())).description).utf8)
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
        // The one-pass String parse (encoder and init(parsing:)) charges and fails alike.
        let viaString = run { try JSONNumber.parse(String(decoding: bytes, as: UTF8.self), meter: &$0) }
        #expect(viaString == expected, "String \(String(decoding: bytes, as: UTF8.self))")
        // The buffer parser's one-pass short path charges the same totals and peak.
        func storage(_ short: Bool) -> String {
            do {
                var meter = try JSONWorkMeter(limits: limits, domain: .core)
                let parsed = try (short ? JSONNumber.parseShort(bytes, 0, bytes.count, meter: &meter) : nil)
                    ?? JSONNumber.parseStorage(bytes, meter: &meter)
                let number = JSONNumber(storage: parsed, lexeme: nil)
                return "\(number.components) \(meter.statistics())"
            } catch { return "\(error)" }
        }
        let viaShort = storage(true)
        #expect(viaShort == storage(false), "short \(String(decoding: bytes, as: UTF8.self))")
        if actual != expected || viaString != expected { break }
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

// MARK: - W2 numbers: inline storage and the fast binary path

private func randomNumberText(_ rng: inout SplitMix) -> String {
    var text = rng.below(2) == 0 ? "-" : ""
    let digits = rng.pick([1, 1, 2, 3, 5, 8, 12, 15, 16, 17, 18, 19, 20, 21, 25, 40])
    var coefficient = ""
    for i in 0..<digits {
        let zeroBias = rng.below(4) == 0
        coefficient.append(Character(String(zeroBias ? 0 : (i == 0 ? 1 + rng.below(9) : rng.below(10)))))
    }
    if rng.below(3) == 0 { coefficient += String(repeating: "0", count: rng.below(6)) }
    let point = rng.below(coefficient.count + 1)
    var integral = String(coefficient.prefix(point)), fraction = String(coefficient.dropFirst(point))
    if integral.isEmpty { integral = "0" }
    while integral.count > 1 && integral.first == "0" { integral.removeFirst() }
    text += integral
    if !fraction.isEmpty { text += "." + fraction } else { fraction = "" }
    switch rng.below(4) {
    case 0: text += "e" + String(rng.below(60) - 30)
    case 1: text += "E+" + String(rng.below(400))
    case 2: text += "e-" + String(rng.below(400))
    default: break
    }
    return text
}

@Test func fastBinaryConversionMatchesTextConversion() throws {
    var rng = SplitMix(state: 0x5EED_0002)
    let limits = JSONLimits.offline
    var texts = ["0", "-0", "0.0", "1", "-1", "0.1", "0.5", "-0.25", "1e22", "1e23", "9007199254740992",
                 "9007199254740993", "9007199254740991", "123456789012345678", "1e-22", "1e-23", "3e-22",
                 "4.9406564584124654e-324", "1.7976931348623157e308", "16777216", "16777217", "1e10", "1e11",
                 "-73.98765432", "40.7127753", "-73.12345000000001", "2.2250738585072014e-308",
                 "2.2250738585072011e-308", "4.9e-324", "2.4703282292062327e-324", "2.4703282292062328e-324",
                 "1.7976931348623158e308", "1.7976931348623159e308", "9007199254740993e10", "1e-342", "1e-343", "1e308", "1e309", "1.5e300", "2.5e-300", "100", "1000000000000000000000"]
    for _ in 0..<8_000 { texts.append(randomNumberText(&rng)) }
    // Long coefficients over the whole exponent range exercise Eisel-Lemire,
    // including subnormals, underflow to zero and overflow.
    for _ in 0..<4_000 {
        let coefficient = rng.next() % SmallDecimal.coefficientLimit
        texts.append((rng.below(2) == 0 ? "-" : "") + String(coefficient) + "e" + String(rng.below(700) - 360))
    }
    for _ in 0..<3_000 {
        let value = Double(bitPattern: rng.next())
        if value.isFinite { texts.append(value.description) }
        let float = Float(bitPattern: UInt32(truncatingIfNeeded: rng.next()))
        if float.isFinite { texts.append(float.description) }
    }
    var fastHits = 0
    for (n, text) in texts.enumerated() {
        let number = try JSONNumber(parsing: text, limits: limits)
        if number.fastBinary(Double.self) != nil { fastHits += 1 }
        // The exact reference proves equality with a bignum loop that grows with the
        // binary exponent; run it where the fast path applies and on a sample elsewhere.
        let policies: [JSONNumberConversionPolicy] = number.fastBinary(Double.self)?.exact != nil || n % 40 == 0
            ? [.rounded, .exact] : [.rounded]
        for policy in policies {
            var a = try JSONWorkMeter(limits: limits, domain: .core)
            var b = try JSONWorkMeter(limits: limits, domain: .core)
            let fast = Result { try number.doubleValue(policy: policy, meter: &a) }
            let reference = Result { try number.doubleValueByText(policy: policy, meter: &b) }
            switch (fast, reference) {
            case (.success(let x), .success(let y)):
                #expect(x.bitPattern == y.bitPattern, "\(text) \(policy): \(x) vs \(y)")
            case (.failure(let x as JSONFailure), .failure(let y as JSONFailure)):
                #expect(x.code == y.code, "\(text) \(policy)")
            default:
                Issue.record("\(text) \(policy): \(fast) vs \(reference)")
            }
        }
        // Float goes through the same fast path in the Codable decoder.
        if let fast = number.fastBinary(Float.self) {
            var meter = try JSONWorkMeter(limits: limits, domain: .core)
            let reference = Float(try number.binaryConversionText(meter: &meter))
            #expect(fast.value.bitPattern == reference?.bitPattern, "Float \(text)")
        }
        if let fast = number.fastBinary(Double.self), let exact = fast.exact {
            var meter = try JSONWorkMeter(limits: limits, domain: .core)
            let proof = try number.compare(to: JSONNumber.exactBinary(fast.value, meter: &meter), meter: &meter)
            #expect(exact == (proof == .orderedSame), "exactness \(text)")
        }
    }
    #expect(fastHits > 2_000)
}

@Test func inlineNumberStorageKeepsSemanticIdentity() throws {
    var rng = SplitMix(state: 0x5EED_0003)
    let limits = JSONLimits.offline
    for _ in 0..<20_000 {
        let text = randomNumberText(&rng)
        let parsed = try JSONNumber(parsing: text, limits: limits)
        let c = parsed.components
        // Components round-trip through both storage forms.
        let rebuilt = JSONNumber(components: c)
        #expect(rebuilt == parsed && rebuilt.hashValue == parsed.hashValue, "\(text)")
        #expect((parsed.small != nil) == (c.digits.count <= SmallDecimal.maxDigits), "\(text)")
        #expect(c.digits.first != 0 || c.digits == [0], "\(text)")
        #expect(c.digits.count == 1 || c.digits.last != 0, "\(text)")
        #expect(parsed.isZero == c.isZero && parsed.isNegative == c.negative, "\(text)")
        #expect(parsed.isInteger == (c.isZero || c.exponent >= 0), "\(text)")
        let integer = Int64(bitPattern: rng.next()) >> rng.below(64)
        let fromInteger = JSONNumber(integer: integer)
        let integerText = try JSONNumber(parsing: String(integer), limits: limits)
        #expect(fromInteger == integerText && fromInteger.hashValue == integerText.hashValue, "\(integer)")
        #expect(fromInteger.components == .integer(integer), "\(integer)")
    }
    // 2.0 normalized spelling: for a Double's shortest digits it is exactly the
    // ECMAScript (RFC 8785) spelling; for any number it parses back to the same value,
    // and the compact-size count matches the bytes.
    for _ in 0..<5_000 {
        let double = Double(bitPattern: rng.next())
        guard double.isFinite else { continue }
        let number = try JSONNumber(parsing: double.description, limits: limits)
        var meter = try JSONWorkMeter(limits: limits, domain: .core)
        #expect(try number.numericText(limits: limits) == number.canonicalText(policy: .preserving, meter: &meter), "\(double)")
    }
    // Integer conversion of inline numbers charges one numeric unit per digit and per
    // trailing zero, as the digit loop does, and fails exactly on overflow.
    for round in 0..<20_000 {
        let coefficient = round == 0 ? 0 : rng.next() % SmallDecimal.coefficientLimit >> rng.below(64)
        let small = SmallDecimal(negative: coefficient != 0 && rng.below(2) == 0, magnitude: coefficient, exponent: Int64(rng.below(6)))
        let number = JSONNumber(small: small)
        var meter = try JSONWorkMeter(limits: limits, domain: .core)
        let power = (0..<small.exponent).reduce(Int64(1)) { r, _ in r * 10 }
        let (scaled, overflow) = Int64(exactly: small.coefficient).map { $0.multipliedReportingOverflow(by: power) } ?? (0, true)
        let value = try? number.integer(as: Int64.self, meter: &meter)
        if overflow { #expect(value == nil || (small.negative && value == Int64.min), "\(small)") }
        else { #expect(value == (small.negative ? -scaled : scaled), "\(small)") }
        if !overflow {
            let units = UInt64(small.digitCount) + (small.coefficient == 0 ? 0 : UInt64(small.exponent))
            #expect(meter.used(.numericWorkUnits) == units, "\(small)")
        }
    }
    // The inline spelling (register digits) matches the array layout for every layout case.
    let exponents: [ClosedRange<Int64>] = [-30...30, -400...400, Int64.min...(Int64.min + 40), (Int64.max - 60)...(Int64.max - 20)]
    for round in 0..<40_000 {
        let magnitude = round < 64 ? UInt64(1) << (round % 64) : rng.next() % SmallDecimal.coefficientLimit >> rng.below(64)
        let range = rng.pick(exponents)
        let small = SmallDecimal(negative: rng.below(2) == 0, magnitude: magnitude,
                                 exponent: range.lowerBound + Int64(rng.below(Int(range.upperBound - range.lowerBound) + 1)))
        var digits: [UInt8] = []
        small.appendDigits(to: &digits)
        var expected: [UInt8] = [], actual: [UInt8] = []
        JSONNumber.layout(negative: small.negative, asciiDigits: digits, exponent: small.exponent, into: &expected)
        JSONNumber(small: small).appendNormalized(to: &actual)
        #expect(actual == expected, "\(small)")
        if actual != expected { break }
    }
    for _ in 0..<5_000 {
        let number = try JSONNumber(parsing: randomNumberText(&rng), limits: limits)
        let text = try number.numericText(limits: limits)
        #expect(try JSONNumber(parsing: text, limits: limits) == number, "\(text)")
        #expect(number.normalizedByteCount == UInt64(text.utf8.count), "\(text)")
    }
    for value in [UInt64.max, 10_000_000_000_000_000_000, 9_999_999_999_999_999_999, 1 << 63] {
        let number = JSONNumber(integer: value)
        let parsed = try JSONNumber(parsing: String(value), limits: limits)
        #expect(number == parsed && number.hashValue == parsed.hashValue && number.components == .integer(value))
    }
}

// MARK: - W3 encoder: scalar fast paths and lazy coding paths

/// A generated model that drives every Encoder entry point the native encoder
/// specializes: typed scalar overloads, the generic path, nil, nested keyed and
/// unkeyed containers, single-value containers and super encoders.
private indirect enum EncodingProbe: Encodable {
    case scalar(Scalar)
    case keyed([(String, EncodingProbe)], typed: Bool)
    case unkeyed([EncodingProbe], typed: Bool)
    case single(Scalar)
    case superKeyed(EncodingProbe)
    enum Scalar {
        case bool(Bool), string(String), double(Double), float(Float), int(Int), int8(Int8), int16(Int16)
        case int32(Int32), int64(Int64), uint(UInt), uint8(UInt8), uint16(UInt16), uint32(UInt32), uint64(UInt64), null
        case decimal(Decimal), url(URL)
    }
    struct Key: CodingKey {
        let stringValue: String
        init(_ string: String) { stringValue = string }
        init?(stringValue: String) { self.init(stringValue) }
        var intValue: Int? { nil }
        init?(intValue: Int) { nil }
    }
    struct Generic<T: Encodable>: Encodable {
        let value: T
        func encode(to encoder: any Encoder) throws { var c = encoder.singleValueContainer(); try c.encode(value) }
    }
    func encode(to encoder: any Encoder) throws {
        switch self {
        case .scalar(let scalar), .single(let scalar):
            var c = encoder.singleValueContainer()
            switch scalar {
            case .bool(let v): try c.encode(v)
            case .string(let v): try c.encode(v)
            case .double(let v): try c.encode(v)
            case .float(let v): try c.encode(v)
            case .int(let v): try c.encode(v)
            case .int8(let v): try c.encode(v)
            case .int16(let v): try c.encode(v)
            case .int32(let v): try c.encode(v)
            case .int64(let v): try c.encode(v)
            case .uint(let v): try c.encode(v)
            case .uint8(let v): try c.encode(v)
            case .uint16(let v): try c.encode(v)
            case .uint32(let v): try c.encode(v)
            case .uint64(let v): try c.encode(v)
            case .null: try c.encodeNil()
            case .decimal(let v): try c.encode(v)
            case .url(let v): try c.encode(v)
            }
        case .keyed(let members, let typed):
            var c = encoder.container(keyedBy: Key.self)
            for (name, value) in members {
                let key = Key(name)
                switch (value, typed) {
                case (.scalar(.double(let v)), true): try c.encode(v, forKey: key)
                case (.scalar(.float(let v)), true): try c.encode(v, forKey: key)
                case (.scalar(.int(let v)), true): try c.encode(v, forKey: key)
                case (.scalar(.uint8(let v)), true): try c.encode(v, forKey: key)
                case (.scalar(.int64(let v)), true): try c.encode(v, forKey: key)
                case (.scalar(.string(let v)), true): try c.encode(v, forKey: key)
                case (.scalar(.bool(let v)), true): try c.encode(v, forKey: key)
                case (.scalar(.null), _): try c.encodeNil(forKey: key)
                case (.scalar(.double(let v)), false): try c.encode(Generic(value: v), forKey: key)
                case (.scalar(.string(let v)), false): try c.encode(Generic(value: v), forKey: key)
                case (.unkeyed(let items, _), true):
                    var nested = c.nestedUnkeyedContainer(forKey: key)
                    for item in items { try nested.encode(item) }
                case (.superKeyed(let inner), _): try inner.encode(to: c.superEncoder(forKey: key))
                default: try c.encode(value, forKey: key)
                }
            }
        case .unkeyed(let items, let typed):
            var c = encoder.unkeyedContainer()
            for item in items {
                switch (item, typed) {
                case (.scalar(.double(let v)), true): try c.encode(v)
                case (.scalar(.float(let v)), true): try c.encode(v)
                case (.scalar(.int(let v)), true): try c.encode(v)
                case (.scalar(.int16(let v)), true): try c.encode(v)
                case (.scalar(.uint64(let v)), true): try c.encode(v)
                case (.scalar(.string(let v)), true): try c.encode(v)
                case (.scalar(.bool(let v)), true): try c.encode(v)
                case (.scalar(.null), _): try c.encodeNil()
                case (.keyed(let members, _), true):
                    var nested = c.nestedContainer(keyedBy: Key.self)
                    for (name, value) in members { try nested.encode(value, forKey: Key(name)) }
                case (.superKeyed(let inner), _): try inner.encode(to: c.superEncoder())
                default: try c.encode(item)
                }
            }
        case .superKeyed(let inner):
            var c = encoder.container(keyedBy: Key.self)
            try inner.encode(to: c.superEncoder())
        }
    }
}

private func randomProbe(_ rng: inout SplitMix, depth: Int) -> EncodingProbe {
    func scalar() -> EncodingProbe.Scalar {
        switch rng.below(15) {
        case 0: return .bool(rng.below(2) == 0)
        case 1: return .string(rng.pick(["", "a", "é", "line\nbreak", "\"q\"", "\u{1F600}", String(repeating: "x", count: 40)]))
        case 2: return .double(rng.pick([0.1, -0.0, 1e300, 5e-324, 123.456, -73.98765432101234, 1e22, 1e23, Double(rng.next() % 1_000_000) / 1000] + (rng.below(4) == 0 ? [.infinity] : [])))
        case 3: return .float(rng.pick([Float(0.1), 3.4e38, 1.17549435e-38, -2.5, Float(rng.below(100_000)) / 7] + (rng.below(4) == 0 ? [.nan] : [])))
        case 4: return .int(Int(bitPattern: UInt(rng.next())) >> rng.below(64))
        case 5: return .int8(Int8(truncatingIfNeeded: rng.next()))
        case 6: return .int16(Int16(truncatingIfNeeded: rng.next()))
        case 7: return .int32(Int32(truncatingIfNeeded: rng.next()))
        case 8: return .int64(Int64(bitPattern: rng.next()))
        case 9: return .uint(UInt(rng.next()))
        case 10: return .uint8(UInt8(truncatingIfNeeded: rng.next()))
        case 11: return .uint16(UInt16(truncatingIfNeeded: rng.next()))
        case 12: return .uint32(UInt32(truncatingIfNeeded: rng.next()))
        case 13: return .uint64(rng.next() >> rng.below(64))
        case 14 where rng.below(3) == 0:
            return .decimal(rng.pick([Decimal(string: "0.1")!, Decimal(string: "-12.50")!, Decimal(string: "123456789012345678901234567890")!, Decimal(0)]))
        case 14 where rng.below(2) == 0:
            return .url(rng.pick([URL(string: "https://example.com/a?b=c")!, URL(string: "file:///tmp/x")!]))
        default: return .null
        }
    }
    if depth >= 4 || rng.below(3) == 0 { return rng.below(4) == 0 ? .single(scalar()) : .scalar(scalar()) }
    switch rng.below(5) {
    case 0, 1:
        var names = Set<String>()
        let members = (0..<rng.below(6)).compactMap { _ -> (String, EncodingProbe)? in
            let name = rng.pick(["a", "b", "c", "d", "key", "ü", "super", "0"])
            guard names.insert(name).inserted else { return nil }
            return (name, randomProbe(&rng, depth: depth + 1))
        }
        return .keyed(members, typed: rng.below(2) == 0)
    case 2, 3: return .unkeyed((0..<rng.below(6)).map { _ in randomProbe(&rng, depth: depth + 1) }, typed: rng.below(2) == 0)
    default: return .superKeyed(randomProbe(&rng, depth: depth + 1))
    }
}

/// The coding path of the first nonfinite number in encoding order, as the native
/// encoder reports it (index keys spelled as decimal integers).
private func nonfinitePath(_ probe: EncodingProbe) -> [String]? {
    switch probe {
    case .scalar(let s), .single(let s):
        switch s {
        case .double(let v): return v.isFinite ? nil : []
        case .float(let v): return v.isFinite ? nil : []
        default: return nil
        }
    case .keyed(let members, let typed):
        for (name, value) in members {
            if typed, case .unkeyed(let items, _) = value {
                for (i, item) in items.enumerated() { if let rest = nonfinitePath(item) { return [name, String(i)] + rest } }
            } else if case .superKeyed(let inner) = value {
                if let rest = nonfinitePath(inner) { return [name] + rest }
            } else if let rest = nonfinitePath(value) { return [name] + rest }
        }
    case .unkeyed(let items, let typed):
        for (i, item) in items.enumerated() {
            if typed, case .keyed(let members, _) = item {
                for (name, value) in members { if let rest = nonfinitePath(value) { return [String(i), name] + rest } }
            } else if case .superKeyed(let inner) = item {
                if let rest = nonfinitePath(inner) { return [String(i)] + rest }
            } else if let rest = nonfinitePath(item) { return [String(i)] + rest }
        }
    case .superKeyed(let inner):
        if let rest = nonfinitePath(inner) { return ["super"] + rest }
    }
    return nil
}

@Test func nativeEncoderMatchesFoundationEncoderValues() throws {
    var rng = SplitMix(state: 0x5EED_0004)
    var compared = 0, failures = 0
    for _ in 0..<1_500 {
        let probe = randomProbe(&rng, depth: 0)
        let foundation = Result { try Foundation.JSONEncoder().encode(probe) }
        let native = Result { try JSONValueEncoder(options: .init(limits: .offline)).encode(probe) }
        switch (foundation, native) {
        case (.success(let data), .success(let value)):
            let expected = try JSONParser(options: .init(limits: .offline)).parse(data)
            #expect(try JSONComparison.equals(value, expected, limits: .offline), "\(probe)")
            // The writer path, which writes the encoder's tree directly, matches writing
            // the materialized value byte for byte, for every writing option.
            var options = JSONWritingOptions(indentation: rng.pick([nil, nil, 0, 2, 4]),
                                             keyOrder: rng.pick([.insertion, .scalar]),
                                             numberStyle: rng.pick([.normalized, .preserved]),
                                             indentationUnit: rng.pick([.spaces, .tabs]))
            options.writesPlainConstructedIntegers = rng.below(2) == 0
            options.limits = .offline
            let bytes = try JSONWriter(options: options).encode(probe, coding: .init(limits: .offline))
            let written = try JSONWriter(options: options).write(value)
            #expect(bytes == written, "\(probe)")
            // Under a tight ceiling the direct path never fails where materializing succeeds.
            var tight = options
            let metric = rng.pick([JSONResourceMetric.outputBytes, .nodes, .retainedBytes, .workUnits])
            tight.limits[metric] = UInt64(rng.below(400))
            if (try? tight.limits.validate()) != nil {
                let direct = Result { try JSONWriter(options: tight).encode(probe, coding: .init(limits: tight.limits)) }
                let reference = Result { () throws -> Data in
                    let state = JSONCodingState(options: .init(limits: tight.limits),
                                                meter: try JSONWorkMeter(limits: tight.limits, domain: .coding))
                    let json = try JSONValueEncoder.encode(probe, state: state)
                    let bytes = try JSONWriter(options: tight).write(json, meter: &state.meter, admitted: true)
                    try state.meter.work(UInt64(bytes.count)); try state.meter.retain(UInt64(bytes.count))
                    return Data(bytes)
                }
                if case .success(let expected) = reference { #expect((try? direct.get()) == expected, "\(metric) \(probe)") }
                if case .failure(let error as JSONFailure) = direct { #expect(error.resource?.metric == metric, "\(error)") }
            }
            compared += 1
        case (.failure(let x as EncodingError), .failure(let y as EncodingError)):
            guard case .invalidValue(_, let a) = x, case .invalidValue(_, let b) = y else {
                Issue.record("\(x) vs \(y)"); continue
            }
            // Foundation spells index keys "Index N" and drops some nested indices,
            // so the native path is checked against the probe's own path.
            _ = a
            #expect(b.codingPath.map(\.stringValue) == nonfinitePath(probe), "\(b.codingPath.map(\.stringValue)) \(probe)")
            failures += 1
        default:
            Issue.record("\(probe): \(foundation) vs \(native)")
        }
    }
    #expect(compared > 1_000 && failures > 20)
}

@Test func codableDecimalAndURLUseFoundationJSONForms() throws {
    struct Model: Codable, Equatable { let amount: Decimal; let link: URL; let values: [Decimal] }
    let model = Model(amount: Decimal(string: "0.1")!, link: URL(string: "https://example.com/p?q=1")!,
                      values: [Decimal(string: "-12.50")!, Decimal(string: "123456789012345678901234567890")!])
    let native = try JSONWriter().encode(model)
    let text = String(decoding: native, as: UTF8.self)
    #expect(text == #"{"amount":0.1,"link":"https://example.com/p?q=1","values":[-12.5,1.2345678901234567890123456789e+29]}"#, "\(text)")
    #expect(try JSONParser().decode(Model.self, from: native) == model)
    #expect(try JSONParser().decode(Model.self, from: Foundation.JSONEncoder().encode(model)) == model)
    #expect(try Foundation.JSONDecoder().decode(Model.self, from: native) == model)
    #expect(throws: DecodingError.self) {
        try JSONParser().decode(Model.self, from: Data(#"{"amount":"x","link":"https://a","values":[]}"#.utf8))
    }
    #expect(throws: DecodingError.self) {
        try JSONParser().decode(Model.self, from: Data(#"{"amount":1e400,"link":"https://a","values":[]}"#.utf8))
    }
    #expect(throws: EncodingError.self) { try JSONWriter().encode([Decimal.nan]) }
}

// MARK: - W4a decoder: scalar fast paths and lazy coding paths

private struct DecodingProbe: Codable, Equatable {
    struct Inner: Codable, Equatable { var x: Double; var tags: [String]; var flag: Bool? }
    var d: Double; var f: Float; var i: Int; var i32: Int32; var i64: Int64; var u64: UInt64
    var s: String; var b: Bool; var o: Int?; var points: [[Double]]; var inner: Inner; var list: [Inner]
    var ints: [Int]; var map: [String: Int]
}

private func randomDecodingProbe(_ rng: inout SplitMix) -> DecodingProbe {
    func inner() -> DecodingProbe.Inner {
        .init(x: Double(rng.next() % 100_000) / 64, tags: (0..<rng.below(3)).map { "t\($0)" }, flag: rng.below(3) == 0 ? nil : rng.below(2) == 0)
    }
    return .init(d: Double(Int64(bitPattern: rng.next()) >> 20) / 1000, f: Float(rng.below(1_000_000)) / 8,
                 i: Int(bitPattern: UInt(rng.next())) >> rng.below(64), i32: Int32(truncatingIfNeeded: rng.next()),
                 i64: Int64(bitPattern: rng.next()), u64: rng.next(), s: rng.pick(["", "a", "é", "\u{1F600}"]),
                 b: rng.below(2) == 0, o: rng.below(2) == 0 ? nil : rng.below(100),
                 points: (0..<rng.below(4)).map { _ in [Double(rng.below(36_000)) / 100 - 180, Double(rng.below(18_000)) / 100 - 90] },
                 inner: inner(), list: (0..<rng.below(3)).map { _ in inner() },
                 ints: (0..<rng.below(4)).map { _ in rng.below(1000) - 500 }, map: Dictionary(uniqueKeysWithValues: (0..<(rng.below(2) == 0 ? 1 : rng.below(40))).map { ("k\($0)", rng.below(10)) }))
}

/// Replaces one random leaf with a value of another kind or range.
private func mutatingLeaf(_ value: JSON, _ rng: inout SplitMix, _ budget: inout Int) -> JSON {
    switch value {
    case .array(let values): return .array(values.map { mutatingLeaf($0, &rng, &budget) })
    case .object(let object):
        return .object(JSONObject(admitted: object.members.map { JSONMember($0.key, value: mutatingLeaf($0.value, &rng, &budget)) }, index: object.exactIndex))
    default:
        guard budget > 0, rng.below(12) == 0 else { return value }
        budget -= 1
        return rng.pick([.string("x"), .null, .boolean(true), .number(try! JSONNumber(parsing: "1.5")),
                         .number(try! JSONNumber(parsing: "1e30")), .number(try! JSONNumber(parsing: "-1")), .array([])])
    }
}

@Test func nativeDecoderMatchesFoundationDecoder() throws {
    var rng = SplitMix(state: 0x5EED_0005)
    var decoded = 0, failed = 0
    for _ in 0..<1_500 {
        let probe = randomDecodingProbe(&rng)
        var value = try JSONParser().parse(Foundation.JSONEncoder().encode(probe))
        var budget = rng.below(3) == 0 ? 0 : 1
        value = mutatingLeaf(value, &rng, &budget)
        let data = try JSONWriter(options: .init(numberStyle: .preserved)).write(value)
        let foundation = Result { try Foundation.JSONDecoder().decode(DecodingProbe.self, from: data) }
        let native = Result { try JSONParser().decode(DecodingProbe.self, from: data) }
        switch (foundation, native) {
        case (.success(let a), .success(let b)):
            #expect(a == b, "\(String(decoding: data, as: UTF8.self))"); decoded += 1
        case (.failure(let a as DecodingError), .failure(let b as DecodingError)):
            func path(_ error: DecodingError) -> [String] {
                let context: DecodingError.Context
                switch error {
                case .typeMismatch(_, let c), .valueNotFound(_, let c), .keyNotFound(_, let c), .dataCorrupted(let c): context = c
                @unknown default: return []
                }
                return context.codingPath.map { $0.intValue.map(String.init) ?? $0.stringValue }
            }
            // Foundation reports unrepresentable numbers (1e30 or 1.5 into an
            // integer field) as dataCorrupted with an empty path; ours names
            // the field. Every other failure must agree on the path.
            if case .dataCorrupted = a, path(a).isEmpty {
                #expect(!path(b).isEmpty, "\(String(decoding: data, as: UTF8.self))")
            } else {
                #expect(path(a) == path(b), "\(path(a)) vs \(path(b)) \(String(decoding: data, as: UTF8.self))")
            }
            failed += 1
        default:
            Issue.record("\(foundation) vs \(native): \(String(decoding: data, as: UTF8.self))")
        }
    }
    #expect(decoded > 500 && failed > 300)
}

/// Objects wide enough for the tape's hashed duplicate check (more than 16 keys),
/// with occasional exact and scalar-distinct duplicates.
private func wideObject(_ rng: inout SplitMix) -> String {
    let count = 14 + rng.below(30)
    var keys = (0..<count).map { "k\($0)" }
    if rng.below(2) == 0 { keys[rng.below(count)] = keys[rng.below(count)] }
    if rng.below(3) == 0 { keys[rng.below(count)] = rng.pick(["k\\u0031", "\\u006b2", "e\u{301}", "\u{e9}"]) }
    let values = ["1", "-2.5e3", "\"x\"", "\"\\u00e9\"", "true", "null", "[1,{}]", "{\"a\":0}"]
    return "{" + keys.map { "\"\($0)\":" + rng.pick(values) }.joined(separator: ",") + "}"
}

@Test func tapeParserMatchesValueParser() throws {
    var rng = SplitMix(state: 0x7A_BE)
    // Grammar, text, number and index ceilings, retained bytes included, must fail
    // alike; only work totals may differ.
    let tight: [JSONResourceMetric] = [.stringBytes, .keyBytes, .aggregateTextBytes, .numberTokenBytes, .numberDigits,
                                       .maxDepth, .arrayItems, .objectMembers, .nodes, .retainedBytes]
    var checked = 0, failures = 0, duplicates = 0
    for case_ in 0..<12_000 {
        let text = rng.below(3) == 0 ? "[" + wideObject(&rng) + "," + rng.pick(["0", "{}", "[]"]) + "]" : value(&rng, depth: 0)
        let bytes = rng.below(4) == 0 ? mutate(text, &rng) : Array(text.utf8)
        var limits = JSONLimits.balanced
        if case_ % 3 == 0 {
            for _ in 0...rng.below(2) {
                let metric = rng.pick(tight)
                limits[metric] = UInt64(rng.below(metric == .retainedBytes ? 3_000 : metric == .maxDepth ? 4 : 40))
            }
            guard (try? limits.validate()) != nil else { continue }
        }
        func run(tape: Bool) -> String {
            do {
                var meter = try JSONWorkMeter(limits: limits, domain: .coding)
                let value: JSON
                if tape {
                    let tape = try JSONBufferParser(bytes, sink: JSONTapeSink()).parse(meter: &meter)
                    var scratch = try JSONWorkMeter(limits: .offline, domain: .coding)
                    value = try tape.value(at: 0, meter: &scratch)
                    // A tape laid out from the value reads back the same value.
                    let relaid = try JSONTape(value: value).value(at: 0, meter: &scratch)
                    guard relaid == value else { return "relaid differs" }
                } else {
                    value = try JSONBufferParser(bytes, sink: JSONValueSink()).parse(meter: &meter)
                }
                let statistics = meter.statistics()
                return "\(String(decoding: try JSONWriter().write(value), as: UTF8.self)) retained \(meter.used(.retainedBytes)) peak \(statistics.peakLogicalRetainedBytes)"
            } catch let failure as JSONFailure {
                if failure.code == .duplicateKey { duplicates += 1 }
                return "\(failure.code) \(String(describing: failure.location)) \(String(describing: failure.resource))"
            } catch { return "\(error)" }
        }
        let expected = run(tape: false)
        let actual = run(tape: true)
        #expect(actual == expected, "\(String(decoding: bytes, as: UTF8.self))")
        if !expected.contains(" retained ") { failures += 1 }
        checked += 1
        if actual != expected { break }
    }
    #expect(failures > checked / 5 && failures < checked * 4 / 5, "\(failures) of \(checked)")
    #expect(duplicates > 100)
}

// MARK: - W5: shortest Double digits without text

@Test func shortestDoubleDigitsMatchSwiftDescription() throws {
    var rng = SplitMix(state: 0x5C_4B_FA_C4)
    var values: [Double] = [0, -0.0, 1, 0.1, 0.3, 2.5, 1e22, 1e23, 9007199254740992, 9007199254740993, 4503599627370497.5,
                            .leastNonzeroMagnitude, 2 * .leastNonzeroMagnitude, 3 * .leastNonzeroMagnitude, .leastNormalMagnitude, .greatestFiniteMagnitude, 5e-324, 1e-7, 123456.789]
    for e in -1074...1023 { values.append(Double(sign: .plus, exponent: e, significand: 1)) }
    for _ in 0..<300_000 {
        switch rng.below(3) {
        case 0: values.append(Double(bitPattern: rng.next()))
        case 1: values.append(Double(Int64(bitPattern: rng.next()) >> rng.below(64)) / Double(sign: .plus, exponent: rng.below(80), significand: 1))
        default: values.append(Double(rng.below(1_000_000)) / [1, 10, 100, 1000, 1e6, 1e9][rng.below(6)])
        }
    }
    var checked = 0
    for value in values where value.isFinite {
        var meter = try JSONWorkMeter(limits: .offline, domain: .core)
        let expected = try JSONNumber.parse(value.description, meter: &meter).small
        guard let actual = SmallDecimal(shortest: value) else {
            // Only subnormals with fewer than three significant digits are left to text.
            #expect(value.isSubnormal && value.magnitude < 1e-321, "\(value)"); continue
        }
        #expect(actual == expected, "\(value.bitPattern) \(value)")
        if actual != expected { break }
        checked += 1
    }
    #expect(checked > 250_000)
    #expect(SmallDecimal(shortest: .nan) == nil && SmallDecimal(shortest: -.infinity) == nil)
    // digitCount estimates from the bit length; check it at every power-of-ten boundary.
    var coefficients: [UInt64] = [0, SmallDecimal.coefficientLimit - 1]
    var power: UInt64 = 1
    for _ in 0..<19 { coefficients += [power - 1, power, power + 1, power * 2 - 1, power * 9 + 1]; power *= 10 }
    for _ in 0..<10_000 { coefficients.append(rng.next() % SmallDecimal.coefficientLimit) }
    for coefficient in coefficients where coefficient < SmallDecimal.coefficientLimit {
        let digits = SmallDecimal(negative: false, coefficient: coefficient, exponent: 0).digitCount
        #expect(digits == String(coefficient).count, "\(coefficient)")
    }
}

@Test func jsoncBufferParserMatchesTokenMachineResultsAndFailures() throws {
    var rng = SplitMix(state: 0x15_0C)
    let decorations = ["/*c*/", "// x\n", "//ü\r\n", "/**/", "/* é */", ",", " ,", "/", "/*", "//", "*/", "\n"]
    let syntaxes: [JSONSyntax] = [.jsonc, .init(allowsComments: true), .init(allowsTrailingCommas: true), .strict]
    var checked = 0, failures = 0
    for case_ in 0..<20_000 {
        var bytes = Array(value(&rng, depth: 0).utf8)
        for _ in 0...rng.below(4) {
            bytes.insert(contentsOf: Array(rng.pick(decorations).utf8), at: rng.below(bytes.count + 1))
        }
        if rng.below(4) == 0 { bytes = mutate(String(decoding: bytes, as: UTF8.self), &rng) }
        let syntax = syntaxes[case_ % syntaxes.count]
        let parser = JSONParser(options: .init(syntax: syntax))
        let expected = outcome(.balanced) { try parser.parseWithTokenMachine(bytes, meter: &$0) }
        let actual = outcome(.balanced) { try parser.parse(bytes, meter: &$0) }
        #expect(actual == expected, "input \(bytes) syntax \(syntax)")
        if case .failure = expected { failures += 1 }
        checked += 1
        if actual != expected { break }
    }
    // Decorations break most inputs; the corpus must still keep enough successes.
    #expect(failures > checked / 5 && checked - failures > checked / 50, "\(failures) of \(checked)")
}

// MARK: - Keyed lookup by stored key hashes

/// Reads its members in a caller-chosen order, with absent keys and every integer width.
private struct ShuffledProbe: Decodable, Equatable {
    struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }
    nonisolated(unsafe) static var order: [String] = []
    var values: [String: String] = [:]
    var present: [String] = []
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        for name in Self.order {
            let key = Key(stringValue: name)
            guard container.contains(key) else { continue }
            present.append(name)
            switch name.utf8.reduce(0, { $0 &+ Int($1) }) % 7 {
            case 0: values[name] = String(describing: try container.decode(UInt8.self, forKey: key))
            case 1: values[name] = String(describing: try container.decode(Int16.self, forKey: key))
            case 2: values[name] = String(describing: try container.decode(UInt32.self, forKey: key))
            case 3: values[name] = String(describing: try container.decode(UInt.self, forKey: key))
            case 4: values[name] = String(describing: try container.decode(Int8.self, forKey: key))
            case 5: values[name] = String(describing: try container.decode(UInt16.self, forKey: key))
            default: values[name] = String(describing: try container.decodeIfPresent(Int.self, forKey: key))
            }
        }
    }
}

@Test func keyedLookupMatchesFoundationInAnyOrder() throws {
    var rng = SplitMix(state: 0x4B_E7)
    var decoded = 0, failed = 0
    for _ in 0..<600 {
        let count = 1 + rng.below(rng.below(2) == 0 ? 12 : 60)
        let names = (0..<count).map { "m\($0)" + (rng.below(5) == 0 ? "é" : "") }
        let values = ["0", "7", "100", "null", "-3", "200", "70000", "-129", "4294967296", "1.5", "\"x\""]
        let wrong = rng.below(3) == 0
        let text = "{" + names.map { "\"\($0)\":" + values[rng.below(wrong && rng.below(count) == 0 ? values.count : 3)] }.joined(separator: ",") + "}"
        var order = names + ["absent", "m\(count + 3)"]
        for index in order.indices.reversed() { order.swapAt(index, rng.below(index + 1)) }
        if rng.below(2) == 0 { order.sort() }
        ShuffledProbe.order = order
        let data = Data(text.utf8)
        let foundation = Result { try Foundation.JSONDecoder().decode(ShuffledProbe.self, from: data) }
        let native = Result { try JSONParser().decode(ShuffledProbe.self, from: data) }
        switch (foundation, native) {
        case (.success(let a), .success(let b)): #expect(a == b, "\(text)"); decoded += 1
        case (.failure, .failure): failed += 1
        default: Issue.record("\(foundation) vs \(native): \(text)")
        }
    }
    #expect(decoded > 50 && failed > 50, "\(decoded) decoded, \(failed) failed")
}

@Test func keyedLookupComparesBytesWhenStoredHashesCollide() throws {
    // Two keys whose FNV-1a hashes share the low 32 bits the tape stores.
    var seen: [UInt32: String] = [:]
    var pair: (String, String)? = nil
    for index in 0..<2_000_000 {
        let key = "c\(index)"
        let low = UInt32(truncatingIfNeeded: JSONTape.keyHash(key))
        if let other = seen[low] { pair = (other, key); break }
        seen[low] = key
    }
    let (first, second) = try #require(pair)
    struct Model: Decodable, Equatable {
        struct Key: CodingKey {
            var stringValue: String
            var intValue: Int? { nil }
            init(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { nil }
        }
        nonisolated(unsafe) static var names: [String] = []
        var values: [Int] = []
        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: Key.self)
            values = try Self.names.map { try container.decode(Int.self, forKey: Key(stringValue: $0)) }
        }
    }
    let filler = (0..<20).map { "\"f\($0)\":0" }.joined(separator: ",")
    for wide in [false, true] {
        let members = "\"\(first)\":1,\"\(second)\":2" + (wide ? "," + filler : "")
        Model.names = [second, first, second]
        #expect(try JSONParser().decode(Model.self, from: Data("{\(members)}".utf8)).values == [2, 1, 2])
        Model.names = [first + "x"]
        #expect(throws: DecodingError.self) { try JSONParser().decode(Model.self, from: Data("{\(members)}".utf8)) }
        // Duplicate detection still compares bytes, not hashes.
        #expect(throws: (any Error).self) { try JSONParser().decode(Model.self, from: Data("{\(members),\"\(first)\":3}".utf8)) }
    }
}

@Test func canonicalBufferWriterMatchesCursorBytesAndFailures() throws {
    var rng = SplitMix(state: 0x0C_A1_07_1C)
    var inputs: [JSON] = []
    for _ in 0..<4_000 {
        guard let parsed = try? JSONParser().parse(Array(value(&rng, depth: 0).utf8)) else { continue }
        inputs.append(strippingLexemes(parsed, &rng))
    }
    // UTF-16 order differs from scalar order for U+E000...U+FFFF against the
    // supplementary planes; short escapes; numbers the preserving policy refuses.
    let fixed = [
        "{\"\u{E000}\":1,\"\u{10000}\":2,\"a\":3,\"\":4,\"\u{FFFF}\":5}",
        #"["\b\t\n\f\r\u0000\u001f\"\\/",1e400,9007199254740993,0.10000000000000001,-0,1E-7,123456789012345678901234]"#,
        #"{"z":{"b":[],"a":{}},"y":[0.1,1e21,1e-6,-1.5e300]}"#,
    ]
    for text in fixed { inputs.append(try JSONParser().parse(Array(text.utf8))) }
    var written = 0
    for (index, json) in inputs.enumerated() {
        var limits = JSONLimits.balanced
        if index % 3 == 0 { limits[.outputBytes] = UInt64(rng.below(120)) }
        for policy in [JSONCanonicalWriter.NumberPolicy.preserving, .rounding] {
            let writer = JSONCanonicalWriter(limits: limits, numberPolicy: policy)
            func run(_ body: (inout JSONWorkMeter) throws -> [UInt8]) -> String {
                do {
                    var meter = try JSONWorkMeter(limits: limits, domain: .writing)
                    return String(decoding: try body(&meter), as: UTF8.self)
                } catch { return "\(error)" }
            }
            let expected = run { try writer.writeWithCursor(json, meter: &$0) }
            let actual = run { try writer.write(json, meter: &$0) }
            #expect(actual == expected)
            if actual != expected { return }
            if !expected.hasPrefix("JSON") { written += 1 }
        }
    }
    #expect(written > 2_000)
}
