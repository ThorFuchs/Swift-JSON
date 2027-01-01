// SPDX-License-Identifier: Apache-2.0
import Testing
@testable import JSON

/// Deterministic SplitMix64, so every run checks the same inputs.
private struct Mix {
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

/// Bytes that sit on either side of every word test's boundaries.
private let edgeBytes: [UInt8] = [0x00, 0x01, 0x09, 0x0a, 0x1f, 0x20, 0x21, 0x22, 0x2f, 0x30, 0x39, 0x3a,
                                  0x5b, 0x5c, 0x5d, 0x7e, 0x7f, 0x80, 0xa0, 0xc3, 0xe2, 0xff, 0x61, 0x7a]

/// Mostly plain runs with an occasional edge byte, so blocks both pass and stop.
private func scanInput(_ rng: inout Mix) -> [UInt8] {
    let plain = rng.pick([UInt8(0x61), 0x20, 0x35, 0xc3])
    return (0..<rng.below(40)).map { _ in rng.below(6) == 0 ? rng.pick(edgeBytes) : plain }
}

/// The word scans stop at a block boundary at or before the first byte that the
/// byte-wise rule rejects, and never pass such a byte.
private func checkScan(_ name: String, _ bytes: [UInt8], start: Int, limit: Int, result: Int, passes: (UInt8) -> Bool) {
    let end = min(limit, bytes.count)
    var reference = start
    while reference < end && passes(bytes[reference]) { reference += 1 }
    let blocks = start + (max(0, reference - start) / 8) * 8
    #expect(result == blocks, "\(name) \(bytes) from \(start) to \(limit): \(result), expected \(blocks)")
}

@Test func swarScansMatchByteWiseRules() {
    var rng = Mix(state: 0x5_3A_12)
    for _ in 0..<40_000 {
        let bytes = scanInput(&rng)
        let start = bytes.isEmpty ? 0 : rng.below(bytes.count + 1)
        let limit = rng.below(3) == 0 ? rng.below(bytes.count + 9) : bytes.count
        checkScan("plain", bytes, start: start, limit: limit,
                  result: JSONSWAR.plainStringRun(bytes, from: start, limit: limit)) {
            $0 >= 0x20 && $0 < 0x80 && $0 != 0x22 && $0 != 0x5c
        }
        let end = max(start, min(limit, bytes.count))
        let special = bytes[start..<end].firstIndex { $0 < 0x20 || $0 == 0x22 || $0 == 0x5c } ?? end
        let text = JSONSWAR.plainText(bytes, from: start, end: limit)
        #expect(JSONSWAR.specialByte(bytes, from: start, end: limit) == special && text.end == special, "\(bytes) from \(start) to \(limit)")
        #expect(!text.ascii || bytes[start..<special].allSatisfy { $0 < 0x80 }, "\(bytes) from \(start) to \(limit)")
        checkScan("space", bytes, start: start, limit: bytes.count,
                  result: JSONSWAR.spaceRun(bytes, from: start)) { $0 == 0x20 }
    }
    // Every single byte value, alone among plain bytes at each block position.
    for value in 0...255 {
        for position in 0..<8 {
            var bytes = [UInt8](repeating: 0x61, count: 16)
            bytes[position] = UInt8(value)
            let plain = value >= 0x20 && value < 0x80 && value != 0x22 && value != 0x5c
            #expect(JSONSWAR.plainStringRun(bytes, from: 0, limit: 16) == (plain ? 16 : 0))
            let unescaped = value >= 0x20 && value != 0x22 && value != 0x5c
            #expect(JSONSWAR.specialByte(bytes, from: 0, end: 16) == (unescaped ? 16 : position))
            bytes = [UInt8](repeating: 0x20, count: 16)
            bytes[position] = UInt8(value)
            #expect(JSONSWAR.spaceRun(bytes, from: 0) == (value == 0x20 ? 16 : 0))
        }
    }
}

@Test func swarStringsAreMadeOnlyFromValidUTF8() {
    var rng = Mix(state: 0x7E_57)
    // Pieces that are valid alone, and lone, truncated, overlong and surrogate ones,
    // among them three-byte pieces as long as their replacement character.
    let pieces: [[UInt8]] = [Array("a".utf8), Array("bcdefgh".utf8), Array("ä".utf8), Array("€".utf8), Array("🦊".utf8),
                             Array("\u{FFFD}".utf8), Array("e\u{301}".utf8), [0x80], [0xC3], [0xE2, 0x82], [0xF0, 0x9F, 0xA6],
                             [0xC0, 0xAF], [0xED, 0xA0, 0x80], [0xF4, 0x90, 0x80, 0x80], [0xFF]]
    for _ in 0..<40_000 {
        let valid = rng.below(2) == 0 ? 7 : pieces.count
        let text = (0..<rng.below(9)).flatMap { _ in pieces[rng.below(valid)] }
        let bytes = [0x22] + text + [0x22], range = 1..<(1 + text.count)
        let made = JSONSWAR.string(bytes, range, ascii: false), expected = String(validating: text, as: UTF8.self)
        #expect(made.map { Array($0.utf8) } == expected.map { Array($0.utf8) }, "\(text)")
        #expect(JSONSWAR.holds(bytes, at: 1, text) && !JSONSWAR.holds(bytes, at: 2, text + [0x22]))
    }
}

@Test func swarEightDigitsMatchesDecimalValue() {
    var rng = Mix(state: 0xD1_617)
    for case_ in 0..<40_000 {
        var bytes = (0..<8).map { _ in UInt8(0x30 + rng.below(10)) }
        if case_ % 3 == 0 { bytes[rng.below(8)] = rng.pick(edgeBytes + [0x2f, 0x3a, 0x2e, 0x65, 0xb0, 0xb9, 0x70, 0x79]) }
        let digits = bytes.allSatisfy { $0 >= 0x30 && $0 <= 0x39 }
        let expected = digits ? bytes.reduce(UInt64(0)) { $0 * 10 + UInt64($1 - 0x30) } : nil
        #expect(JSONSWAR.eightDigits(bytes, at: 0, limit: 8) == expected, "\(bytes)")
        #expect(JSONSWAR.eightDigits(bytes, at: 0, limit: 7) == nil)
        #expect(JSONSWAR.eightDigits(bytes, at: 1, limit: 8) == nil)
    }
    #expect(JSONSWAR.eightDigits(Array("99999999".utf8), at: 0, limit: 8) == 99_999_999)
    #expect(JSONSWAR.eightDigits(Array("00000000".utf8), at: 0, limit: 8) == 0)
}

/// Digit-heavy number tokens: long integer and fraction parts, leading zeros,
/// exponents, and tokens around the 19-digit one-pass bound.
private func digitNumber(_ rng: inout Mix) -> String {
    func digits(_ count: Int, leadingZero: Bool = true) -> String {
        String((0..<count).map { index in
            Character(String(index == 0 && !leadingZero ? 1 + rng.below(9) : rng.below(10)))
        })
    }
    var text = rng.below(3) == 0 ? "-" : ""
    text += rng.below(4) == 0 ? "0" : digits(1 + rng.below(24), leadingZero: false)
    if rng.below(4) != 0 {
        text += "." + String(repeating: "0", count: rng.pick([0, 0, 1, 3, 8, 9])) + digits(rng.below(22))
    }
    if rng.below(4) == 0 { text += rng.pick(["e", "E-", "e+"]) + digits(1 + rng.below(3)) }
    if rng.below(8) == 0 { text += rng.pick(["x", ".", "e", "-1"]) }
    return text
}

@Test func swarNumberScanMatchesPerByteParse() throws {
    var rng = Mix(state: 0x4E_0B)
    var short = 0
    for _ in 0..<30_000 {
        let bytes = Array(digitNumber(&rng).utf8)
        func run(_ fast: Bool) -> String {
            do {
                var meter = try JSONWorkMeter(limits: .balanced, domain: .core)
                let parsed = try (fast ? JSONNumber.parseShort(bytes, 0, bytes.count, meter: &meter) : nil)
                    ?? JSONNumber.parseStorage(bytes, meter: &meter)
                return "\(JSONNumber(storage: parsed, lexeme: nil).components) \(meter.statistics())"
            } catch { return "\(error)" }
        }
        let expected = run(false)
        #expect(run(true) == expected, "\(String(decoding: bytes, as: UTF8.self))")
        if (try? { var meter = try JSONWorkMeter(limits: .balanced, domain: .core)
                   return try JSONNumber.parseShort(bytes, 0, bytes.count, meter: &meter) }()) ?? nil != nil { short += 1 }
    }
    // Most tokens must take the one-pass path that the word scan speeds up.
    #expect(short > 10_000)
}

/// Strings and indentation long enough to cross several eight-byte blocks.
private func longDocument(_ rng: inout Mix) -> [UInt8] {
    let pieces = ["abcdefgh", "a", " ", "ü", "€", "𝄞", "\\n", "\\\"", "\\\\", "\\u0041", "\"", "\\", "\u{7f}", "\t", "\u{1}"]
    var string = "\""
    for _ in 0..<rng.below(12) { string += rng.below(3) == 0 ? rng.pick(pieces) : "abcdefgh" }
    string += "\""
    let pad = String(repeating: " ", count: rng.below(20))
    let text = "[\n" + pad + string + ",\n" + pad + "{\"" + "k".padding(toLength: rng.below(20), withPad: "x", startingAt: 0)
        + "\": " + digitNumber(&rng) + "}" + pad + "]"
    var bytes = Array(text.utf8)
    if rng.below(6) == 0, !bytes.isEmpty { bytes[rng.below(bytes.count)] = rng.pick(edgeBytes) }
    return bytes
}

@Test func swarParserAndWriterMatchByteWisePaths() throws {
    var rng = Mix(state: 0x7_0_5A)
    var parsed = 0
    for _ in 0..<8_000 {
        let bytes = longDocument(&rng)
        let parser = JSONParser()
        func run(_ body: (inout JSONWorkMeter) throws -> JSON) -> String {
            do {
                var meter = try JSONWorkMeter(limits: .balanced, domain: .parsing)
                return String(decoding: try JSONWriter().write(try body(&meter)), as: UTF8.self)
            } catch { return "\(error)" }
        }
        let expected = run { try parser.parseWithTokenMachine(bytes, meter: &$0) }
        #expect(run { try parser.parse(bytes, meter: &$0) } == expected, "\(bytes)")
        guard let value = try? parser.parse(bytes) else { continue }
        parsed += 1
        // The buffer writer (word scan for escapes) and the cursor writer agree.
        let writer = JSONWriter(options: .init(indentation: rng.pick([nil, 2])))
        var meterA = try JSONWorkMeter(limits: .balanced, domain: .writing)
        var meterB = try JSONWorkMeter(limits: .balanced, domain: .writing)
        #expect(try writer.write(value, meter: &meterA) == writer.writeWithCursor(value, meter: &meterB))
    }
    #expect(parsed > 3_000)
}
