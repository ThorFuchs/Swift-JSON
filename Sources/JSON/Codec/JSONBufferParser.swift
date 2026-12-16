// SPDX-License-Identifier: Apache-2.0
/// Complete-buffer parser: the same strict grammar, failures and limits as
/// `JSONTokenMachine` + `JSONValueAssembler`, without their per-byte state machine.
///
/// The streaming adapters still feed bytes one at a time through the token machine.
/// For a whole document in memory this parser lexes each token with tight loops over
/// the buffer, charges the meter once per token run instead of once per byte, and
/// hands each finished token to a sink: `JSONValueSink` builds `JSON` values (each
/// object's exact-key index serves both duplicate detection and the finished object),
/// `JSONTapeSink` writes a flat `JSONTape` for Codable decoding.
///
/// Parity rules with the token machine, which the differential tests check:
/// - A token is lexed completely before the grammar judges it, so lexical and
///   resource failures inside a token win over a misplaced token.
/// - Per-byte ceilings (`stringBytes`/`keyBytes`, `aggregateTextBytes`,
///   `numberTokenBytes`, `retainedBytes`) fail at the same byte: runs are charged in
///   bulk only up to the smallest headroom, and the remainder is charged byte by byte.
/// - Failure codes and byte offsets are the token machine's.
/// Work units are charged per token and run, so reported `workUnits` are lower.
package struct JSONBufferParser<Sink: JSONBufferSink>: ~Copyable {
    private struct Frame {
        var object: Bool
        var expectation: Expectation
        var count: UInt64 = 0
    }
    private enum Expectation { case objectFirstKey, objectKey, colon, objectValue, objectEnd, arrayFirstValue, arrayValue, arrayEnd }
    private enum Token {
        case leftObject, rightObject, leftArray, rightArray, colon, comma
        case string(JSONBufferText), number(JSONNumber.Storage, Range<Int>), boolean(Bool), null
    }

    private let bytes: [UInt8]
    private let syntax: JSONSyntax
    private var index = 0
    private var frames: [Frame] = []
    private var rootStarted = false
    private var finished = false
    private var sink: Sink

    package init(_ bytes: [UInt8], syntax: JSONSyntax = .strict, sink: Sink) {
        self.bytes = bytes; self.syntax = syntax; self.sink = sink
    }

    package consuming func parse(meter: inout JSONWorkMeter) throws -> Sink.Output {
        try meter.require(.inputBytes, UInt64(bytes.count))
        try meter.charge(.inputBytes, UInt64(bytes.count))
        try meter.work(UInt64(bytes.count))
        while let (token, start) = try nextToken(meter: &meter) {
            try accept(token, start: UInt64(start), meter: &meter)
        }
        try meter.checkpoint()
        guard finished && frames.isEmpty else {
            throw JSONFailure(.syntax, code: .unexpectedEOF, location: .init(byteOffset: UInt64(bytes.count)))
        }
        return sink.finish(bytes)
    }

    // MARK: Grammar (mirrors JSONTokenMachine.accept and JSONValueAssembler)

    private var expectingKey: Bool {
        guard let expectation = frames.last?.expectation else { return false }
        return expectation == .objectFirstKey || expectation == .objectKey
    }
    private func failure(_ start: UInt64, _ code: JSONFailure.Code = .invalidSyntax) -> JSONFailure {
        .init(.syntax, code: code, location: .init(byteOffset: start))
    }
    private mutating func beginValue(_ start: UInt64, meter: inout JSONWorkMeter) throws {
        if frames.isEmpty {
            guard !rootStarted else { throw failure(start, .trailingData) }
            rootStarted = true
        } else {
            let last = frames.count - 1
            switch frames[last].expectation {
            case .objectValue: frames[last].expectation = .objectEnd
            case .arrayFirstValue, .arrayValue:
                frames[last].count = try meter.adding(.arrayItems, frames[last].count, 1)
                frames[last].expectation = .arrayEnd
            default: throw failure(start)
            }
        }
        try meter.charge(.nodes)
        if meter.domain == .streaming { try meter.charge(.totalScannedNodes) }
    }
    /// The slot a finished value takes in its parent: one member or array slot.
    private mutating func place(meter: inout JSONWorkMeter) throws {
        guard let parent = frames.last else { finished = true; return }
        try meter.retain(parent.object ? JSONLogicalWeights.member : JSONLogicalWeights.arraySlot)
    }
    private mutating func scalar(_ start: UInt64, meter: inout JSONWorkMeter) throws {
        try beginValue(start, meter: &meter); try meter.retain(JSONLogicalWeights.node)
        try place(meter: &meter)
    }
    private mutating func accept(_ token: Token, start: UInt64, meter: inout JSONWorkMeter) throws {
        switch token {
        case .comma:
            guard !frames.isEmpty else { throw failure(start) }
            let last = frames.count - 1
            switch frames[last].expectation {
            case .objectEnd: frames[last].expectation = .objectKey
            case .arrayEnd: frames[last].expectation = .arrayValue
            default: throw failure(start)
            }
        case .colon:
            guard frames.last?.expectation == .colon else { throw failure(start) }
            frames[frames.count - 1].expectation = .objectValue
        case .rightObject, .rightArray:
            guard let frame = frames.last else { throw failure(start) }
            let object: Bool
            if case .rightObject = token { object = true } else { object = false }
            // A trailing comma leaves objectKey/arrayValue, reachable only after a comma.
            if object {
                guard frame.expectation == .objectFirstKey || frame.expectation == .objectEnd
                        || (syntax.allowsTrailingCommas && frame.expectation == .objectKey) else { throw failure(start) }
            } else {
                guard frame.expectation == .arrayFirstValue || frame.expectation == .arrayEnd
                        || (syntax.allowsTrailingCommas && frame.expectation == .arrayValue) else { throw failure(start) }
            }
            frames.removeLast(); try meter.release(JSONLogicalWeights.frame)
            try place(meter: &meter)
            try sink.close(object: object, meter: &meter)
        case .string(let text) where expectingKey:
            let last = frames.count - 1
            guard try sink.key(text, in: bytes, meter: &meter) else { throw failure(start, .duplicateKey) }
            frames[last].count = try meter.adding(.objectMembers, frames[last].count, 1)
            frames[last].expectation = .colon
        case .leftObject, .leftArray:
            try beginValue(start, meter: &meter)
            try meter.require(.maxDepth, UInt64(frames.count) + 1)
            try meter.retain(JSONLogicalWeights.frame)
            try meter.retain(JSONLogicalWeights.node)
            let object: Bool
            if case .leftObject = token { object = true } else { object = false }
            frames.append(Frame(object: object, expectation: object ? .objectFirstKey : .arrayFirstValue))
            try sink.open(object: object, meter: &meter)
        case .string(let text):
            try scalar(start, meter: &meter); try sink.string(text, in: bytes, meter: &meter)
        case .number(let storage, let range):
            try scalar(start, meter: &meter); try sink.number(storage, range: range, in: bytes, meter: &meter)
        case .boolean(let boolean):
            try scalar(start, meter: &meter); try sink.boolean(boolean, meter: &meter)
        case .null:
            try scalar(start, meter: &meter); try sink.null(meter: &meter)
        }
    }

    // MARK: Lexer (mirrors JSONLexer)

    private func failure(at offset: Int, _ code: JSONFailure.Code = .invalidSyntax) -> JSONFailure {
        .init(.syntax, code: code, location: .init(byteOffset: UInt64(offset)))
    }
    private var eof: JSONFailure { failure(at: bytes.count, .unexpectedEOF) }

    private mutating func nextToken(meter: inout JSONWorkMeter) throws -> (Token, Int)? {
        let count = bytes.count
        while index < count {
            let byte = bytes[index]
            if byte == 32 || byte == 9 || byte == 10 || byte == 13 { index += 1; continue }
            guard byte == 47, syntax.allowsComments else { break }
            try comment()
        }
        guard index < count else { return nil }
        let start = index, byte = bytes[index]
        try meter.work()
        switch byte {
        case 123: index += 1; return (.leftObject, start)
        case 125: index += 1; return (.rightObject, start)
        case 91: index += 1; return (.leftArray, start)
        case 93: index += 1; return (.rightArray, start)
        case 58: index += 1; return (.colon, start)
        case 44: index += 1; return (.comma, start)
        case 34: index += 1; return (.string(try string(key: expectingKey, meter: &meter)), start)
        case 45, 48...57: let (storage, range) = try number(meter: &meter); return (.number(storage, range), start)
        case 116: try literal([116, 114, 117, 101]); return (.boolean(true), start)
        case 102: try literal([102, 97, 108, 115, 101]); return (.boolean(false), start)
        case 110: try literal([110, 117, 108, 108]); return (.null, start)
        default: throw failure(at: start)
        }
    }

    /// Skips one JSONC comment starting at the `/` under `index`. Comment text must be
    /// valid UTF-8 and is otherwise unrestricted; a line comment ends before LF or CR.
    private mutating func comment() throws {
        let start = index, count = bytes.count
        index += 1
        guard index < count else { throw eof }
        switch bytes[index] {
        case 47:
            index += 1
            while index < count {
                let byte = bytes[index]
                if byte == 10 || byte == 13 { return }
                if byte >= 128 { try utf8Sequence() } else { index += 1 }
            }
        case 42:
            index += 1
            while index < count {
                let byte = bytes[index]
                if byte == 42, index + 1 < count, bytes[index + 1] == 47 { index += 2; return }
                if byte >= 128 { try utf8Sequence() } else { index += 1 }
            }
            throw failure(at: start, .unterminatedComment)
        default: throw failure(at: start)
        }
    }

    /// Validates one multi-byte UTF-8 sequence at `index` and moves past it, with the
    /// string lexer's failure offsets.
    private mutating func utf8Sequence() throws {
        let count = bytes.count, byte = bytes[index]
        let remaining: Int, minimum: UInt32
        var scalar: UInt32
        switch byte {
        case 194...223: remaining = 1; scalar = UInt32(byte & 31); minimum = 0x80
        case 224...239: remaining = 2; scalar = UInt32(byte & 15); minimum = 0x800
        case 240...244: remaining = 3; scalar = UInt32(byte & 7); minimum = 0x10000
        default: throw failure(at: index, .invalidUTF8)
        }
        index += 1
        for step in 1...remaining {
            guard index < count else { throw eof }
            let next = bytes[index]
            guard (128...191).contains(next) else { throw failure(at: index, .invalidUTF8) }
            scalar = (scalar << 6) | UInt32(next & 63)
            if step == remaining {
                guard scalar >= minimum, scalar <= 0x10ffff, !(0xd800...0xdfff).contains(scalar) else {
                    throw failure(at: index, .invalidUTF8)
                }
            }
            index += 1
        }
    }

    private mutating func literal(_ expected: [UInt8]) throws {
        for byte in expected.dropFirst() {
            index += 1
            guard index < bytes.count else { throw eof }
            guard bytes[index] == byte else { throw failure(at: index) }
        }
        index += 1
    }

    private mutating func number(meter: inout JSONWorkMeter) throws -> (JSONNumber.Storage, Range<Int>) {
        let start = index, count = bytes.count
        index += 1
        while index < count && Self.numberByte(bytes[index]) { index += 1 }
        // Per-byte charges in the lexer: numberTokenBytes ceiling, then one retained byte.
        let length = UInt64(index - start)
        let tokenLimit = meter.limits[.numberTokenBytes]
        let retainHeadroom = JSONBufferHeadroom.of(meter, .retainedBytes)
        if length > tokenLimit || length > retainHeadroom {
            let fits = min(tokenLimit, retainHeadroom)
            try meter.retain(fits)
            for attempted in (fits + 1)...length {
                try meter.require(.numberTokenBytes, attempted); try meter.retain(1)
            }
        } else {
            try meter.require(.numberTokenBytes, length); try meter.retain(length)
        }
        let storage: JSONNumber.Storage
        do {
            if let short = try JSONNumber.parseShort(bytes, start, index, meter: &meter) { storage = short }
            else { storage = try JSONNumber.parseStorage(bytes[start..<index], meter: &meter) }
        } catch let failure as JSONFailure where failure.code == .invalidNumber && failure.location == nil {
            throw JSONFailure(failure.category, code: failure.code, location: .init(byteOffset: UInt64(start)), resource: failure.resource)
        }
        try meter.release(length)
        return (storage, start..<index)
    }
    @inline(__always) private static func numberByte(_ byte: UInt8) -> Bool {
        switch byte { case 48...57, 46, 101, 69, 43, 45: true; default: false }
    }

    /// Decoded text bytes are charged as the lexer charges each appended byte:
    /// `require(stringBytes|keyBytes, n)`, `charge(aggregateTextBytes)`, `retain(1)`.
    /// Runs below every headroom are charged in bulk; past it, byte by byte.
    private struct TextCharges {
        let metric: JSONResourceMetric
        let bound: UInt64
        var length: UInt64 = 0
        var exact = false
        init(key: Bool, meter: borrowing JSONWorkMeter) {
            metric = key ? .keyBytes : .stringBytes
            bound = min(meter.limits[metric], JSONBufferHeadroom.of(meter, .aggregateTextBytes),
                        JSONBufferHeadroom.of(meter, .retainedBytes))
        }
        /// Bytes that `appendRun` may still count without an exact charge.
        var bulkRoom: Int { exact || length >= bound ? 0 : Int(clamping: bound - length) }
        /// Counts a run that fits `bulkRoom`.
        @inline(__always) mutating func appendRun(_ run: Int) { length &+= UInt64(run) }
        @inline(__always) mutating func append(meter: inout JSONWorkMeter) throws {
            if !exact && length < bound { length &+= 1; return }
            try appendExactly(meter: &meter)
        }
        private mutating func appendExactly(meter: inout JSONWorkMeter) throws {
            if !exact { try commit(meter: &meter); exact = true }
            try meter.require(metric, length + 1); try meter.charge(.aggregateTextBytes); try meter.retain(1)
            length += 1
        }
        mutating func commit(meter: inout JSONWorkMeter) throws {
            guard !exact, length > 0 else { return }
            try meter.require(metric, length); try meter.charge(.aggregateTextBytes, length); try meter.retain(length)
        }
    }

    private mutating func string(key: Bool, meter: inout JSONWorkMeter) throws -> JSONBufferText {
        let count = bytes.count
        var charges = TextCharges(key: key, meter: meter)
        let start = index
        var decoded: [UInt8]? = nil
        while true {
            // A run without escapes (ASCII and complete, valid multi-byte sequences): no
            // copy, and charged as one run while it stays inside the bound. Anything else,
            // and the bytes past the bound, take the per-byte paths below.
            let runStart = index
            var scan = index
            let limit = min(count, scan &+ charges.bulkRoom)
            while scan < limit {
                let byte = bytes[scan]
                if byte &- 32 < 96 {
                    if byte == 34 || byte == 92 { break }
                    scan &+= 1
                } else if byte >= 128, let length = validSequence(at: scan, limit: limit) {
                    scan &+= length
                } else { break }
            }
            charges.appendRun(scan &- runStart)
            index = scan
            while index < count {
                let byte = bytes[index]
                guard byte &- 32 < 96, byte != 34, byte != 92 else { break }
                try charges.append(meter: &meter)
                index += 1
            }
            if decoded != nil, runStart < index { decoded!.append(contentsOf: bytes[runStart..<index]) }
            guard index < count else { throw eof }
            let byte = bytes[index]
            if byte == 34 {
                let text = JSONBufferText(range: start..<index, decoded: decoded)
                index += 1
                try charges.commit(meter: &meter)
                let length = charges.length
                // The lexer's String copy is transient; the decoded bytes stay retained.
                try meter.work(length); try meter.retain(length); try meter.release(length)
                return text
            }
            if byte == 92 {
                if decoded == nil { decoded = Array(bytes[start..<index]) }
                index += 1
                guard index < count else { throw eof }
                let escaped = bytes[index]
                switch escaped {
                case 34, 92, 47: try charges.append(meter: &meter); decoded!.append(escaped)
                case 98: try charges.append(meter: &meter); decoded!.append(8)
                case 102: try charges.append(meter: &meter); decoded!.append(12)
                case 110: try charges.append(meter: &meter); decoded!.append(10)
                case 114: try charges.append(meter: &meter); decoded!.append(13)
                case 116: try charges.append(meter: &meter); decoded!.append(9)
                case 117:
                    var value = try hex4(), last = index
                    if (0xd800...0xdbff).contains(value) {
                        index += 1; guard index < count else { throw eof }
                        guard bytes[index] == 92 else { throw failure(at: index) }
                        index += 1; guard index < count else { throw eof }
                        guard bytes[index] == 117 else { throw failure(at: index) }
                        let low = try hex4(); last = index
                        guard (0xdc00...0xdfff).contains(low) else { throw failure(at: last) }
                        value = 0x10000 + (value - 0xd800) * 1024 + low - 0xdc00
                    } else {
                        guard !(0xdc00...0xdfff).contains(value) else { throw failure(at: last) }
                    }
                    guard let scalar = Unicode.Scalar(value) else { throw failure(at: last) }
                    for byte in String(scalar).utf8 { try meter.work(); try charges.append(meter: &meter); decoded!.append(byte) }
                default: throw failure(at: index)
                }
                index += 1
                continue
            }
            guard byte >= 32 else { throw failure(at: index) }
            // Multi-byte UTF-8: the lead is classified, then each continuation is
            // checked before it is appended; the scalar range is checked at the last one.
            let remaining: Int, minimum: UInt32
            var scalar: UInt32
            switch byte {
            case 194...223: remaining = 1; scalar = UInt32(byte & 31); minimum = 0x80
            case 224...239: remaining = 2; scalar = UInt32(byte & 15); minimum = 0x800
            case 240...244: remaining = 3; scalar = UInt32(byte & 7); minimum = 0x10000
            default: throw failure(at: index, .invalidUTF8)
            }
            try charges.append(meter: &meter); decoded?.append(byte); index += 1
            for step in 1...remaining {
                guard index < count else { throw eof }
                let next = bytes[index]
                guard (128...191).contains(next) else { throw failure(at: index, .invalidUTF8) }
                scalar = (scalar << 6) | UInt32(next & 63)
                if step == remaining {
                    guard scalar >= minimum, scalar <= 0x10ffff, !(0xd800...0xdfff).contains(scalar) else {
                        throw failure(at: index, .invalidUTF8)
                    }
                }
                try charges.append(meter: &meter); decoded?.append(next); index += 1
            }
        }
    }

    /// The length of the well-formed UTF-8 sequence starting at `start` and ending
    /// before `limit`, or nil (the per-byte path then reports the exact failure).
    @inline(__always)
    private func validSequence(at start: Int, limit: Int) -> Int? {
        let lead = bytes[start]
        let length: Int, minimum: UInt32
        var scalar: UInt32
        switch lead {
        case 194...223: length = 2; scalar = UInt32(lead & 31); minimum = 0x80
        case 224...239: length = 3; scalar = UInt32(lead & 15); minimum = 0x800
        case 240...244: length = 4; scalar = UInt32(lead & 7); minimum = 0x10000
        default: return nil
        }
        guard length <= limit &- start else { return nil }
        for offset in 1..<length {
            let next = bytes[start &+ offset]
            guard next & 0xC0 == 0x80 else { return nil }
            scalar = (scalar << 6) | UInt32(next & 63)
        }
        guard scalar >= minimum, scalar <= 0x10ffff, !(0xd800...0xdfff).contains(scalar) else { return nil }
        return length
    }

    /// Reads the four hex digits after `\u`; leaves `index` on the last digit.
    private mutating func hex4() throws -> UInt32 {
        var value: UInt32 = 0
        for _ in 0..<4 {
            index += 1
            guard index < bytes.count else { throw eof }
            let byte = bytes[index]
            let digit: UInt32
            switch byte {
            case 48...57: digit = UInt32(byte - 48)
            case 65...70: digit = UInt32(byte - 55)
            case 97...102: digit = UInt32(byte - 87)
            default: throw failure(at: index)
            }
            value = value * 16 + digit
        }
        return value
    }
}
