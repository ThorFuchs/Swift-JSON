// SPDX-License-Identifier: Apache-2.0
/// Eight-byte (SWAR, "SIMD within a register") scans over byte arrays: one load and a
/// few word operations decide eight bytes at once. Every function reads only whole
/// blocks inside `0..<bytes.count` (checked before each load) and returns where a
/// byte-wise loop must take over, so callers keep their exact per-byte semantics for
/// the bytes the word test does not clear.
@safe package enum JSONSWAR {
    private static let ones: UInt64 = 0x0101_0101_0101_0101
    private static let highs: UInt64 = 0x8080_8080_8080_8080

    /// Whether any byte of `word` is zero (exact, no false positives).
    @inline(__always) private static func hasZero(_ word: UInt64) -> Bool {
        (word &- ones) & ~word & highs != 0
    }
    /// Whether any byte of `word` equals `byte`.
    @inline(__always) private static func has(_ word: UInt64, _ byte: UInt8) -> Bool {
        hasZero(word ^ (ones &* UInt64(byte)))
    }
    /// Whether any byte of `word` is below 0x20 or at least 0x80.
    @inline(__always) private static func hasControlOrHigh(_ word: UInt64) -> Bool {
        ((word &- ones &* 0x20) | word) & highs != 0
    }
    /// Whether any byte of `word` is below 0x20 (bytes at or above 0x80 pass).
    @inline(__always) private static func hasControl(_ word: UInt64) -> Bool {
        (word &- ones &* 0x20) & ~word & highs != 0
    }

    /// The end of the leading whole blocks in `start..<limit` made only of printable
    /// ASCII other than `"` and `\`: the bytes a JSON string copies unchanged.
    @inline(__always)
    package static func plainStringRun(_ bytes: [UInt8], from start: Int, limit: Int) -> Int {
        let end = Swift.min(limit, bytes.count)
        guard start >= 0, end &- start >= 8 else { return start }
        return bytes.withUnsafeBytes { raw in
            var index = start
            while index &+ 8 <= end {
                let word = UInt64(littleEndian: unsafe raw.loadUnaligned(fromByteOffset: index, as: UInt64.self))
                if hasControlOrHigh(word) || has(word, 34) || has(word, 92) { break }
                index &+= 8
            }
            return index
        }
    }

    /// The first byte in `start..<end` that a JSON string cannot hold as it is (a control
    /// character, `"` or `\`), or `end`; UTF-8 bytes pass unchecked.
    @inline(__always)
    package static func specialByte(_ bytes: [UInt8], from start: Int, end limit: Int) -> Int {
        plainText(bytes, from: start, end: limit).end
    }
    /// `specialByte`, and whether every byte before it is ASCII. `ascii` can be false for
    /// ASCII text that shares its last block with a later UTF-8 byte.
    @inline(__always)
    package static func plainText(_ bytes: [UInt8], from start: Int, end limit: Int) -> (end: Int, ascii: Bool) {
        let end = Swift.min(limit, bytes.count)
        guard start >= 0, start < end else { return (start, true) }
        return bytes.withUnsafeBytes { raw in
            var index = start, seen: UInt64 = 0
            while index &+ 8 <= end {
                let word = UInt64(littleEndian: unsafe raw.loadUnaligned(fromByteOffset: index, as: UInt64.self))
                seen |= word
                let quote = word ^ (ones &* 34), backslash = word ^ (ones &* 92)
                // Borrows only run upward, so the lowest marked byte is exact.
                let marked = ((word &- ones &* 0x20) & ~word) | ((quote &- ones) & ~quote) | ((backslash &- ones) & ~backslash)
                if marked & highs != 0 { return (index &+ (marked & highs).trailingZeroBitCount / 8, seen & highs == 0) }
                index &+= 8
            }
            while index < end {
                let byte = unsafe raw[index]
                if byte < 32 || byte == 34 || byte == 92 { break }
                seen |= UInt64(byte); index &+= 1
            }
            return (index, seen & highs == 0)
        }
    }

    /// Whether `bytes` holds all of `text` at `start`.
    @inline(__always)
    package static func holds(_ bytes: [UInt8], at start: Int, _ text: [UInt8]) -> Bool {
        text.withUnsafeBytes { unsafe holds(bytes, at: start, $0) }
    }
    /// The String of the UTF-8 text in `range`; nil when it is not valid UTF-8. `ascii`
    /// states that the text is known to be ASCII.
    @inline(__always)
    package static func string(_ bytes: [UInt8], _ range: Range<Int>, ascii: Bool) -> String? {
        // `String(decoding:)` replaces invalid sequences, so the bytes then differ.
        // (`String(validating:)` is not specialized and looks up metadata on every call.)
        var text = String(decoding: bytes[range], as: UTF8.self)
        if ascii { return text }
        let same = text.withUTF8 { unsafe $0.count == range.count && holds(bytes, at: range.lowerBound, UnsafeRawBufferPointer($0)) }
        return same ? text : nil
    }
    @inline(__always)
    private static func holds(_ bytes: [UInt8], at start: Int, _ other: UnsafeRawBufferPointer) -> Bool {
        let count = other.count
        guard start >= 0, count <= bytes.count &- start else { return false }
        return bytes.withUnsafeBytes { raw in
            var index = 0
            while index &+ 8 <= count {
                guard unsafe raw.loadUnaligned(fromByteOffset: start &+ index, as: UInt64.self)
                    == other.loadUnaligned(fromByteOffset: index, as: UInt64.self) else { return false }
                index &+= 8
            }
            while index < count {
                guard unsafe raw[start &+ index] == other[index] else { return false }
                index &+= 1
            }
            return true
        }
    }

    /// A seeded 64-bit fingerprint of `bytes[start..<end]`, eight bytes per step.
    /// It only selects candidates; callers compare the bytes of every hit.
    @inline(__always)
    package static func fingerprint(_ bytes: [UInt8], from start: Int, to end: Int, seed: UInt64) -> UInt64 {
        precondition(start >= 0 && start <= end && end <= bytes.count)
        return bytes.withUnsafeBytes { raw in
            var hash = seed ^ UInt64(truncatingIfNeeded: end &- start), index = start
            @inline(__always) func mix(_ word: UInt64) {
                hash = (hash ^ word) &* 0x9E37_79B9_7F4A_7C15
                hash ^= hash >> 32
            }
            while index &+ 8 <= end {
                mix(unsafe raw.loadUnaligned(fromByteOffset: index, as: UInt64.self))
                index &+= 8
            }
            var tail: UInt64 = 0
            while index < end { tail = tail << 8 | UInt64(unsafe raw[index]); index &+= 1 }
            mix(tail)
            return hash
        }
    }

    /// The end of the leading whole blocks of eight spaces from `start`.
    @inline(__always)
    package static func spaceRun(_ bytes: [UInt8], from start: Int) -> Int {
        let end = bytes.count
        guard start >= 0, end &- start >= 8 else { return start }
        return bytes.withUnsafeBytes { raw in
            var index = start
            while index &+ 8 <= end,
                  unsafe raw.loadUnaligned(fromByteOffset: index, as: UInt64.self) == 0x2020_2020_2020_2020 {
                index &+= 8
            }
            return index
        }
    }

    /// The value of the eight ASCII digits at `start` (first digit most significant),
    /// or nil when fewer than eight bytes remain before `limit` or one is not a digit.
    @inline(__always)
    package static func eightDigits(_ bytes: [UInt8], at start: Int, limit: Int) -> UInt64? {
        let end = Swift.min(limit, bytes.count)
        guard start >= 0, end &- start >= 8 else { return nil }
        let word = bytes.withUnsafeBytes { raw in
            UInt64(littleEndian: unsafe raw.loadUnaligned(fromByteOffset: start, as: UInt64.self))
        }
        // Every byte is 0x30...0x39: its high nibble is 3 and adding 6 keeps it 3.
        let nibbles: UInt64 = 0xF0F0_F0F0_F0F0_F0F0
        guard (word & nibbles) | (((word &+ 0x0606_0606_0606_0606) & nibbles) >> 4) == 0x3333_3333_3333_3333 else { return nil }
        // Combine digit pairs, then quadruples, then the two halves (Lemire).
        var value = word &- 0x3030_3030_3030_3030
        value = value &* 10 &+ (value >> 8)
        let mask: UInt64 = 0x0000_00FF_0000_00FF
        value = ((value & mask) &* 0x000F_4240_0000_0064 &+ ((value >> 16) & mask) &* 0x0000_2710_0000_0001) >> 32
        return value
    }
}
