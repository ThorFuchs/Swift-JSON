// SPDX-License-Identifier: Apache-2.0
// Public bounded content digest (admission H01). Not a security primitive:
// no keyed hashing, no constant-time claim.

/// A 32-byte SHA-256 content digest (FIPS 180-4).
public struct JSONSHA256Digest: Sendable, Hashable, CustomStringConvertible {
    /// The 32 digest bytes, most significant first.
    public let bytes: [UInt8]

    fileprivate init(words: [UInt32]) {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(32)
        for word in words {
            for shift in stride(from: 24, through: 0, by: -8) { bytes.append(UInt8(truncatingIfNeeded: word >> UInt32(shift))) }
        }
        self.bytes = bytes
    }

    /// Parses exactly 64 lowercase hexadecimal characters, optionally prefixed by `sha256:`.
    /// Uppercase digits, whitespace and other lengths are rejected.
    ///
    /// - Parameter text: The digest text, for example a `JSONEnvelope` digest.
    public init?(hexadecimal text: String) {
        var utf8 = Array(text.utf8)
        let prefix = Array("sha256:".utf8)
        if utf8.starts(with: prefix) { utf8.removeFirst(prefix.count) }
        guard utf8.count == 64 else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(32)
        func value(_ digit: UInt8) -> UInt8? {
            switch digit {
            case 48...57: digit - 48
            case 97...102: digit - 87
            default: nil
            }
        }
        var index = 0
        while index < 64 {
            guard let high = value(utf8[index]), let low = value(utf8[index + 1]) else { return nil }
            bytes.append(high << 4 | low)
            index += 2
        }
        self.bytes = bytes
    }

    /// 64 lowercase hexadecimal characters.
    public var hexadecimal: String {
        let digits = Array("0123456789abcdef".utf8)
        var output: [UInt8] = []
        output.reserveCapacity(64)
        for byte in bytes { output.append(digits[Int(byte >> 4)]); output.append(digits[Int(byte & 15)]) }
        return String(decoding: output, as: UTF8.self)
    }

    /// `sha256:<hexadecimal>`, the spelling used by `JSONEnvelope`.
    public var description: String { "sha256:" + hexadecimal }
}

/// Streaming, bounded SHA-256 for content digests.
///
/// One hasher owns one resource meter for its whole life, so `inputBytes` and `workUnits`
/// accumulate across `update` calls and never reset. Exhaustion throws a `JSONFailure`
/// resource violation in the `core` domain; cancellation is checked inside the loop and
/// throws `JSONFailure.cancelled`. After any throw the hasher must be discarded.
public struct JSONSHA256: ~Copyable {
    private var meter: JSONWorkMeter
    private var state: JSONSHA256Core.State

    /// Starts a hash that charges all of its work to one meter built from `limits`.
    ///
    /// - Parameter limits: The finite budgets for the whole hash; `offline` by default.
    /// - Throws: `JSONFailure` if `limits` is invalid or below the fixed scratch and setup cost.
    public init(limits: JSONLimits = .offline) throws {
        var meter = try JSONWorkMeter(limits: limits, domain: .core)
        state = try JSONSHA256Core.begin(accounting: &meter)
        self.meter = meter
    }

    /// Absorbs `bytes`. Callers may split a message at any byte boundary.
    ///
    /// - Parameter bytes: The next part of the message.
    /// - Throws: `JSONFailure` when a budget is exhausted, or `JSONFailure.cancelled`.
    public mutating func update<C: Collection>(_ bytes: C) throws where C.Element == UInt8 {
        try JSONSHA256Core.absorb(bytes, into: &state, accounting: &meter)
    }

    /// Pads the message and returns its digest. Consumes the hasher.
    ///
    /// - Throws: `JSONFailure` when a budget is exhausted, or `JSONFailure.cancelled`.
    public consuming func finalize() throws -> JSONSHA256Digest {
        // Swift 6.2: take the fields out of consuming self first; passing
        // &state and &meter directly is flagged as overlapping access.
        var state = self.state
        var meter = self.meter
        let words = try JSONSHA256Core.finish(&state, accounting: &meter)
        try meter.hashWork(32)
        try meter.hashRelease(JSONSHA256Core.scratchBytes)
        return JSONSHA256Digest(words: words)
    }

    /// The digest of `bytes` in one call.
    ///
    /// - Parameters:
    ///   - bytes: The complete message.
    ///   - limits: The finite budgets for the hash; `offline` by default.
    /// - Throws: `JSONFailure` when a budget is exhausted, or `JSONFailure.cancelled`.
    public static func digest<C: Collection>(_ bytes: C, limits: JSONLimits = .offline) throws
        -> JSONSHA256Digest where C.Element == UInt8 {
        var hasher = try JSONSHA256(limits: limits)
        try hasher.update(bytes)
        return try hasher.finalize()
    }
}
