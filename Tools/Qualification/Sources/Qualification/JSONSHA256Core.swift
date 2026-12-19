// SPDX-License-Identifier: Apache-2.0
// Original implementation of FIPS 180-4 SHA-256. The public content-digest API
// (JSONSHA256, admission H01) is a thin metered wrapper over this streaming core.
// This file is mirrored byte-for-byte by the trusted qualification executable;
// Scripts/public_check.py checks that mirror. Production uses JSONWorkMeter.
package protocol JSONHashAccounting: ~Copyable {
    mutating func hashWork(_ amount: UInt64) throws
    mutating func hashRetain(_ bytes: UInt64) throws
    mutating func hashRelease(_ bytes: UInt64) throws
    mutating func hashInput(_ bytes: UInt64) throws
}
package enum JSONHashFailure: Error { case lengthOverflow }

package enum JSONSHA256Core {
    // Fixed immutable standard constants, shared like the pinned Unicode tables.
    private static let constants: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
    ]
    private static func rotate(_ value: UInt32, by count: UInt32) -> UInt32 {
        (value >> count) | (value << (32 &- count))
    }
    /// Work units of one compression: 48 schedule rows and 64 rounds of <=64
    /// primitive units each (shifts, accesses, arithmetic), plus state load and fold.
    private static let compressionWork: UInt64 = 48 * 64 + 8 + 64 * 64 + 32
    /// Work units of clearing the 16 message words after a compression.
    private static let clearWork: UInt64 = 16 * 2

    /// Charges one compression up front, then runs it. The meter splits the charge
    /// into cancellation quanta, so checks stay at most `cancellationQuantum` apart
    /// while the arithmetic itself runs without per-round metering.
    private static func compress<B: JSONHashAccounting & ~Copyable>(
        _ words: inout [UInt32], state: inout [UInt32], accounting: inout B
    ) throws {
        try accounting.hashWork(compressionWork)
        words.withUnsafeMutableBufferPointer { w in
            state.withUnsafeMutableBufferPointer { s in
                constants.withUnsafeBufferPointer { k in unsafe compressBlock(w, s, k) }
            }
        }
    }

    private static func compressBlock(
        _ w: UnsafeMutableBufferPointer<UInt32>, _ s: UnsafeMutableBufferPointer<UInt32>,
        _ k: UnsafeBufferPointer<UInt32>
    ) {
        for i in 16..<64 {
            let x = unsafe w[i &- 15], y = unsafe w[i &- 2]
            let s0 = rotate(x, by: 7) ^ rotate(x, by: 18) ^ (x >> 3)
            let s1 = rotate(y, by: 17) ^ rotate(y, by: 19) ^ (y >> 10)
            // Wrapping UInt32 addition is required by SHA-256, never resource math.
            unsafe w[i] = unsafe w[i &- 16] &+ s0 &+ w[i &- 7] &+ s1
        }
        var a = unsafe s[0], b = unsafe s[1], c = unsafe s[2], d = unsafe s[3]
        var e = unsafe s[4], f = unsafe s[5], g = unsafe s[6], h = unsafe s[7]
        for i in 0..<64 {
            let s1 = rotate(e, by: 6) ^ rotate(e, by: 11) ^ rotate(e, by: 25)
            let choice = (e & f) ^ (~e & g)
            let t1 = unsafe h &+ s1 &+ choice &+ k[i] &+ w[i]
            let s0 = rotate(a, by: 2) ^ rotate(a, by: 13) ^ rotate(a, by: 22)
            let majority = (a & b) ^ (a & c) ^ (b & c)
            let t2 = s0 &+ majority
            h = g; g = f; f = e; e = d &+ t1
            d = c; c = b; b = a; a = t1 &+ t2
        }
        unsafe s[0] = unsafe s[0] &+ a; unsafe s[1] = unsafe s[1] &+ b
        unsafe s[2] = unsafe s[2] &+ c; unsafe s[3] = unsafe s[3] &+ d
        unsafe s[4] = unsafe s[4] &+ e; unsafe s[5] = unsafe s[5] &+ f
        unsafe s[6] = unsafe s[6] &+ g; unsafe s[7] = unsafe s[7] &+ h
    }

    private static func clear<B: JSONHashAccounting & ~Copyable>(
        _ words: inout [UInt32], accounting: inout B
    ) throws {
        try accounting.hashWork(clearWork)
        for i in 0..<16 { words[i] = 0 }
    }
    /// Fixed scratch: 8 state words + 64 schedule words + 8 compression words + a fixed frame.
    package static let scratchBytes: UInt64 = 336

    /// Streaming state. `begin` retains `scratchBytes`; the owner releases them once,
    /// after `finish` or on abandonment.
    package struct State: Sendable {
        fileprivate var state: [UInt32] = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
                                           0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]
        fileprivate var words = Array(repeating: UInt32(0), count: 64)
        fileprivate var used = 0
        fileprivate var length: UInt64 = 0
        fileprivate init() {}
    }

    package static func begin<B: JSONHashAccounting & ~Copyable>(accounting: inout B) throws -> State {
        try accounting.hashRetain(scratchBytes)
        do { try accounting.hashWork(72) } catch { try? accounting.hashRelease(scratchBytes); throw error }
        return State()
    }

    /// Absorbs `bytes`. Input and work are charged once per run of bytes that fills
    /// (or ends inside) a 64-byte block, before those bytes are absorbed, so totals
    /// equal a per-byte charge and no byte is absorbed past an exhausted budget.
    package static func absorb<C: Collection, B: JSONHashAccounting & ~Copyable>(
        _ bytes: C, into hash: inout State, accounting: inout B
    ) throws where C.Element == UInt8 {
        let handled: Bool? = try bytes.withContiguousStorageIfAvailable { buffer in
            try unsafe absorbBuffer(UnsafeRawBufferPointer(buffer), into: &hash, accounting: &accounting)
            return true
        }
        if handled != nil { return }
        var chunk: [UInt8] = []
        chunk.reserveCapacity(4096)
        for byte in bytes {
            chunk.append(byte)
            if chunk.count == 4096 {
                try chunk.withUnsafeBytes { try unsafe absorbBuffer($0, into: &hash, accounting: &accounting) }
                chunk.removeAll(keepingCapacity: true)
            }
        }
        try chunk.withUnsafeBytes { try unsafe absorbBuffer($0, into: &hash, accounting: &accounting) }
    }

    private static func absorbBuffer<B: JSONHashAccounting & ~Copyable>(
        _ bytes: UnsafeRawBufferPointer, into hash: inout State, accounting: inout B
    ) throws {
        var offset = 0
        let total = bytes.count
        while offset < total {
            let count = min(64 &- hash.used, total &- offset)
            guard hash.length <= UInt64.max / 8 - UInt64(count) else { throw JSONHashFailure.lengthOverflow }
            hash.length += UInt64(count)
            try accounting.hashInput(hash.length); try accounting.hashWork(8 * UInt64(count))
            hash.words.withUnsafeMutableBufferPointer { w in
                if count == 64 {
                    // Whole block: load 16 big-endian words directly (the words are clear).
                    for word in 0..<16 {
                        let base = offset &+ word &* 4
                        unsafe w[word] = unsafe UInt32(bytes[base]) << 24 | UInt32(bytes[base &+ 1]) << 16
                            | UInt32(bytes[base &+ 2]) << 8 | UInt32(bytes[base &+ 3])
                    }
                } else {
                    for index in 0..<count {
                        let position = hash.used &+ index
                        unsafe w[position >> 2] |= unsafe UInt32(bytes[offset &+ index]) << UInt32(24 &- (position & 3) &* 8)
                    }
                }
            }
            hash.used += count; offset += count
            if hash.used == 64 {
                try compress(&hash.words, state: &hash.state, accounting: &accounting)
                try clear(&hash.words, accounting: &accounting)
                hash.used = 0
            }
        }
    }

    /// Applies padding and returns the eight final state words. Scratch stays retained.
    package static func finish<B: JSONHashAccounting & ~Copyable>(
        _ hash: inout State, accounting: inout B
    ) throws -> [UInt32] {
        try accounting.hashWork(8)
        hash.words[hash.used / 4] |= UInt32(0x80) << (24 - (hash.used % 4) * 8)
        if hash.used >= 56 {
            try compress(&hash.words, state: &hash.state, accounting: &accounting)
            try clear(&hash.words, accounting: &accounting)
        }
        try accounting.hashWork(8)
        let bits = hash.length * 8 // Length was checked before increment, no overflow.
        hash.words[14] = UInt32(bits >> 32); hash.words[15] = UInt32(truncatingIfNeeded: bits)
        try compress(&hash.words, state: &hash.state, accounting: &accounting)
        return hash.state
    }

    /// Returns 64 lowercase ASCII hex bytes, retaining that output in the caller's
    /// ledger. Scratch is released on success, rejection or cancellation.
    package static func hexadecimal<C: Collection, B: JSONHashAccounting & ~Copyable>(
        _ bytes: C, accounting: inout B
    ) throws -> String where C.Element == UInt8 {
        var hash = try begin(accounting: &accounting)
        defer { try? accounting.hashRelease(scratchBytes) }
        try absorb(bytes, into: &hash, accounting: &accounting)
        let state = try finish(&hash, accounting: &accounting)
        try accounting.hashRetain(128) // Hex buffer and result are simultaneously live.
        var releaseOutput = true
        defer { if releaseOutput { try? accounting.hashRelease(128) } }
        var output: [UInt8] = []; output.reserveCapacity(64)
        for word in state {
            for shift in stride(from: 28, through: 0, by: -4) {
                try accounting.hashWork(4)
                let nibble = UInt8((word >> shift) & 15)
                output.append(nibble < 10 ? nibble + 48 : nibble + 87)
            }
        }
        try accounting.hashWork(64)
        let result = String(decoding: output, as: UTF8.self)
        try accounting.hashRelease(64); releaseOutput = false
        return result
    }
}
