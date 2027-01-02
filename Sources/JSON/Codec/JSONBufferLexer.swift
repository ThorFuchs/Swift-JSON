// SPDX-License-Identifier: Apache-2.0
/// The token lexer of complete buffers, shared by `JSONBufferParser` (which judges
/// the grammar and feeds a sink) and `JSONReader` (which lets generated model code
/// ask for the next value). It lexes each token with tight loops over the input and
/// charges the meter per token or run, with the per-byte ceilings and failure
/// offsets of `JSONLexer`.
package struct JSONBufferLexer {
    package let bytes: [UInt8]
    package let syntax: JSONSyntax
    package let interoperability: JSONInteroperability
    package var index = 0

    package init(_ bytes: [UInt8], syntax: JSONSyntax = .strict, interoperability: JSONInteroperability = .unrestricted) {
        self.bytes = bytes; self.syntax = syntax; self.interoperability = interoperability
    }

    /// Skips whitespace (and comments when the syntax allows them); whether a byte follows.
    @inline(__always)
    package mutating func skipTrivia() throws -> Bool {
        let count = bytes.count
        while index < count {
            let byte = bytes[index]
            if byte == 32 || byte == 9 || byte == 10 || byte == 13 {
                index += 1
                // Indentation: runs of spaces go eight at a time.
                if index < count && bytes[index] == 32 { index = JSONSWAR.spaceRun(bytes, from: index) }
                continue
            }
            guard byte == 47, syntax.allowsComments else { return true }
            try comment()
        }
        return false
    }


    func failure(at offset: Int, _ code: JSONFailure.Code = .invalidSyntax) -> JSONFailure {
        .init(.syntax, code: code, location: .init(byteOffset: UInt64(offset)))
    }
    var eof: JSONFailure { failure(at: bytes.count, .unexpectedEOF) }

    /// Skips one JSONC comment starting at the `/` under `index`. Comment text must be
    /// valid UTF-8 and is otherwise unrestricted; a line comment ends before LF or CR.
    mutating func comment() throws {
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
    mutating func utf8Sequence() throws {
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

    mutating func literal(_ expected: [UInt8]) throws {
        for byte in expected.dropFirst() {
            index += 1
            guard index < bytes.count else { throw eof }
            guard bytes[index] == byte else { throw failure(at: index) }
        }
        index += 1
    }

    mutating func number(meter: inout JSONWorkMeter) throws -> (JSONNumber.Storage, Range<Int>) {
        let start = index, count = bytes.count
        // The common short token is scanned once; its end is the token's end when the
        // next byte cannot continue a number token.
        let scan = JSONNumber.TokenScan(bytes, start, count)
        if let scan, scan.end == count || !Self.numberByte(bytes[scan.end]) { index = scan.end }
        else {
            index += 1
            while index < count && Self.numberByte(bytes[index]) { index += 1 }
        }
        // Per-byte charges in the lexer: numberTokenBytes ceiling, then one retained byte.
        let length = UInt64(index - start)
        let tokenLimit = meter.ceiling(.numberTokenBytes)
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
            if let scan, scan.end == index, let short = try scan.charge(meter: &meter) { storage = short }
            else { storage = try JSONNumber.parseStorage(bytes[start..<index], meter: &meter) }
        } catch let failure as JSONFailure where failure.code == .invalidNumber && failure.location == nil {
            throw JSONFailure(failure.category, code: failure.code, location: .init(byteOffset: UInt64(start)), resource: failure.resource)
        }
        try meter.release(length)
        try interoperability.admit(number: JSONNumber(storage: storage, lexeme: nil), at: UInt64(start), meter: &meter)
        return (storage, start..<index)
    }
    @inline(__always) static func numberByte(_ byte: UInt8) -> Bool {
        switch byte { case 48...57, 46, 101, 69, 43, 45: true; default: false }
    }

    typealias TextCharges = JSONBufferTextCharges

    /// The string token at `index` when it has no escapes and fits the bulk path.
    /// On a miss nothing is consumed or charged; the ordinary lexer decides.
    /// Keep speculative scanning/copying inside one cancellation quantum, and
    /// retain the ordinary lexer's charge order, even at tight cumulative limits.
    @inline(__always)
    mutating func plainString(meter: inout JSONWorkMeter) throws -> String? {
        guard interoperability.allowsNoncharacters else { return nil }
        let room = min(TextCharges(key: false, meter: meter).bulkRoom,
                       Int(clamping: JSONBufferHeadroom.of(meter, .retainedBytes) / 2),
                       Int(meter.ceiling(.cancellationQuantum)))
        let start = index &+ 1, count = bytes.count
        guard start <= count else { return nil }
        let (end, ascii) = JSONSWAR.plainText(bytes, from: start, end: start &+ min(room, count &- start))
        guard end < count, bytes[end] == 34, let made = JSONSWAR.string(bytes, start..<end, ascii: ascii) else { return nil }
        try meter.work()
        index = end &+ 1
        try chargePlainText(UInt64(end &- start), .stringBytes, meter: &meter)
        return made
    }
    /// Consumes the exact quoted expected key, with the same opening, lexer and
    /// lookup charges as the ordinary key-token path.
    @inline(__always)
    mutating func expectedKey(_ quoted: [UInt8], meter: inout JSONWorkMeter) throws -> Bool {
        guard quoted.count >= 2, interoperability.allowsNoncharacters else { return false }
        let length = quoted.count &- 2
        let room = min(TextCharges(key: true, meter: meter).bulkRoom,
                       Int(clamping: JSONBufferHeadroom.of(meter, .retainedBytes) / 2),
                       Int(meter.ceiling(.cancellationQuantum)))
        guard length <= room, JSONSWAR.holds(bytes, at: index, quoted) else { return false }
        try meter.work()
        index &+= quoted.count
        try chargePlainText(UInt64(length), .keyBytes, meter: &meter)
        try meter.work(UInt64(length))
        return true
    }
    /// Match TextCharges.commit and the lexer's transient String-copy charge.
    /// In particular, do not combine work before committing the text counters:
    /// the first structured failure and attemptedUsage are observable.
    @inline(__always)
    private func chargePlainText(_ length: UInt64, _ metric: JSONResourceMetric, meter: inout JSONWorkMeter) throws {
        if length > 0 {
            try meter.require(metric, length); try meter.charge(.aggregateTextBytes, length)
            try meter.retain(length)
        }
        try meter.work(length); try meter.retain(length); try meter.release(length)
    }

    mutating func string(key: Bool, meter: inout JSONWorkMeter) throws -> JSONBufferText {
        let count = bytes.count
        var charges = TextCharges(key: key, meter: meter)
        let start = index
        var decoded: [UInt8]? = nil
        while true {
            // A run without escapes (ASCII and complete, valid multi-byte sequences): no
            // copy, and charged as one run while it stays inside the bound. Anything else,
            // and the bytes past the bound, take the per-byte paths below.
            let runStart = index
            let limit = min(count, index &+ charges.bulkRoom)
            // Whole blocks of printable ASCII go eight bytes at a time.
            var scan = JSONSWAR.plainStringRun(bytes, from: index, limit: limit)
            while scan < limit {
                let byte = bytes[scan]
                if byte &- 32 < 96 {
                    if byte == 34 || byte == 92 { break }
                    scan &+= 1
                } else if byte >= 128, let length = validSequence(at: scan, limit: limit) {
                    scan = JSONSWAR.plainStringRun(bytes, from: scan &+ length, limit: limit)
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
                if !interoperability.allowsNoncharacters {
                    // Located at the opening quote, the token's start.
                    let quote = UInt64(start - 1)
                    if let decoded { try interoperability.admit(text: decoded, at: quote, meter: &meter) }
                    else { try interoperability.admit(text: bytes[text.range], at: quote, meter: &meter) }
                }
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
    func validSequence(at start: Int, limit: Int) -> Int? {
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
    mutating func hex4() throws -> UInt32 {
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

/// Decoded text bytes are charged as the lexer charges each appended byte:
/// `require(stringBytes|keyBytes, n)`, `charge(aggregateTextBytes)`, `retain(1)`.
/// Runs below every headroom are charged in bulk; past it, byte by byte.
struct JSONBufferTextCharges {
    let metric: JSONResourceMetric
    let bound: UInt64
    var length: UInt64 = 0
    var exact = false
    init(key: Bool, meter: borrowing JSONWorkMeter) {
        metric = key ? .keyBytes : .stringBytes
        bound = min(meter.ceiling(metric), JSONBufferHeadroom.of(meter, .aggregateTextBytes),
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
