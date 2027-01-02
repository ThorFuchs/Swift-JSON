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

    /// The end of the leading whole blocks in `start..<end` without a byte that a JSON
    /// string must escape (control characters, `"` and `\`); UTF-8 bytes pass.
    @inline(__always)
    package static func unescapedRun(_ bytes: [UInt8], from start: Int, end limit: Int) -> Int {
        let end = Swift.min(limit, bytes.count)
        guard start >= 0, end &- start >= 8 else { return start }
        return bytes.withUnsafeBytes { raw in
            var index = start
            while index &+ 8 <= end {
                let word = UInt64(littleEndian: unsafe raw.loadUnaligned(fromByteOffset: index, as: UInt64.self))
                if hasControl(word) || has(word, 34) || has(word, 92) { break }
                index &+= 8
            }
            return index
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
