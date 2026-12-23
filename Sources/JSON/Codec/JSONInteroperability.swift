// SPDX-License-Identifier: Apache-2.0
// Original implementation of the message constraints of RFC 7493 (I-JSON).

/// Extra requirements on JSON that other software must read without surprises.
///
/// JSON itself allows numbers of any size and every Unicode scalar, and Swift-JSON
/// keeps both exactly. Many receivers do not: JavaScript and most other parsers read
/// numbers as IEEE 754 binary64 values. ``iJSON`` is the profile of RFC 7493 (I-JSON)
/// for such receivers. It is opt-in for reading and for writing:
///
/// ```swift
/// let parser = JSONParser(options: .init(interoperability: .iJSON))
/// _ = try parser.parse("[9007199254740993]")   // throws numberBeyondBinary64
/// ```
///
/// A profile only refuses values. It never rounds a number, repairs text or changes
/// what is written. A refused value fails with ``JSONFailure/Category/interoperability``,
/// so it stays distinguishable from malformed JSON; when reading, the location is the
/// start of the refused token.
///
/// UTF-8, unique decoded member names and paired surrogate escapes, which RFC 7493 also
/// requires, need no option: Swift-JSON enforces them on every input.
public struct JSONInteroperability: Sendable, Hashable {
    /// Which numbers a profile accepts.
    public enum NumberRule: Sendable, Hashable {
        /// Every number, as RFC 8259 allows.
        case unrestricted
        /// Numbers inside the finite binary64 range. A receiver may lose digits, as in
        /// `9007199254740993` or `3.141592653589793238`, but never reads infinity, or
        /// zero for a number that is not zero.
        case binary64Range
        /// Numbers that survive binary64: reading one as binary64 and writing its
        /// shortest round-trip digits, as JavaScript does, gives the same decimal.
        ///
        /// `0.1`, `1e23` and `9007199254740991` pass. `9007199254740993`, `1e400` and
        /// numbers with more digits than binary64 keeps are refused. An accepted number
        /// also passes ``JSONCanonicalWriter/NumberPolicy/preserving``.
        case binary64
    }
    /// The accepted numbers.
    public var numbers: NumberRule
    /// Whether strings and member names may hold Unicode noncharacters: U+FDD0 through
    /// U+FDEF and the last two code points of every plane, such as U+FFFE.
    public var allowsNoncharacters: Bool
    /// Whether the document must be an object or array, which RFC 7493 section 4.1
    /// recommends for receivers that follow the older RFC 4627.
    public var requiresContainerRoot: Bool
    /// Creates a profile; by default it adds no requirement.
    ///
    /// - Parameters:
    ///   - numbers: The accepted numbers.
    ///   - allowsNoncharacters: Whether text may hold Unicode noncharacters.
    ///   - requiresContainerRoot: Whether the document must be an object or array.
    public init(numbers: NumberRule = .unrestricted, allowsNoncharacters: Bool = true, requiresContainerRoot: Bool = false) {
        self.numbers = numbers; self.allowsNoncharacters = allowsNoncharacters
        self.requiresContainerRoot = requiresContainerRoot
    }
    /// No requirement beyond RFC 8259 and Swift-JSON's strict grammar; the default everywhere.
    public static let unrestricted = JSONInteroperability()
    /// The message constraints of RFC 7493 section 2: numbers that survive binary64 and
    /// text without noncharacters.
    ///
    /// The recommendations of section 4 are not part of it. Set
    /// ``requiresContainerRoot`` for the one about the document's root, or
    /// ``numbers`` to ``NumberRule/binary64Range`` to accept lost digits.
    public static let iJSON = JSONInteroperability(numbers: .binary64, allowsNoncharacters: false)
}

extension JSONInteroperability {
    private static func failure(_ code: JSONFailure.Code, _ offset: UInt64?) -> JSONFailure {
        .init(.interoperability, code: code, location: offset.map { .init(byteOffset: $0) })
    }
    /// Refuses a scalar document when the profile asks for an object or array.
    @inline(__always) package func admitScalarRoot(at offset: UInt64? = nil) throws {
        if requiresContainerRoot { throw Self.failure(.scalarRoot, offset) }
    }
    /// Refuses valid UTF-8 text with a noncharacter when the profile excludes them.
    @inline(__always) package func admit(text: some Collection<UInt8>, at offset: UInt64? = nil, meter: inout JSONWorkMeter) throws {
        if !allowsNoncharacters { try Self.refuseNoncharacters(text, at: offset, meter: &meter) }
    }
    private static func refuseNoncharacters(_ text: some Collection<UInt8>, at offset: UInt64?, meter: inout JSONWorkMeter) throws {
        try meter.work(UInt64(text.count))
        // In UTF-8, U+FDD0...U+FDEF are EF B7 90...AF. The last two code points of a plane
        // end in BF BE or BF BF. Before that comes EF in plane 0, and otherwise a second
        // byte with four set low bits: three continuation bytes in a row occur only in
        // four-byte sequences, so the pattern never spans two scalars.
        var first: UInt8 = 0, second: UInt8 = 0
        for byte in text {
            if byte >= 0x90 {
                if first == 0xEF, second == 0xB7, byte <= 0xAF { throw failure(.noncharacter, offset) }
                if byte & 0xFE == 0xBE, second == 0xBF, first == 0xEF || first & 0xCF == 0x8F {
                    throw failure(.noncharacter, offset)
                }
            }
            first = second; second = byte
        }
    }
    /// Refuses a number the profile excludes.
    @inline(__always) package func admit(number: @autoclosure () -> JSONNumber, at offset: UInt64? = nil, meter: inout JSONWorkMeter) throws {
        if numbers != .unrestricted { try restrict(number(), at: offset, meter: &meter) }
    }
    private func restrict(_ number: JSONNumber, at offset: UInt64?, meter: inout JSONWorkMeter) throws {
        try meter.work(subsystem: .numericWorkUnits)
        if number.isZero { return }
        // The decimal exponent of the leading digit. Inside this range every decimal is a
        // normal binary64 value, and 15 digits or fewer always survive the round trip.
        let digits = Int64(number.coefficientDigitCount)
        let (leading, overflow) = Int64(number.normalizedExponent).addingReportingOverflow(digits - 1)
        if !overflow, (-307...307).contains(leading), numbers == .binary64Range || digits <= 15 { return }
        // Shortest round-trip digits are 17 at most.
        if numbers == .binary64, digits > 17 { throw Self.failure(.numberBeyondBinary64, offset) }
        // The usual 16 or 17 digits: compare with the shortest digits, without building text.
        if numbers == .binary64, let small = number.small, let value = number.fastBinary(Double.self)?.value,
           let shortest = SmallDecimal(shortest: value) {
            if shortest == small { return }
            throw Self.failure(.numberBeyondBinary64, offset)
        }
        do {
            if numbers == .binary64 { _ = try number.canonicalText(policy: .preserving, meter: &meter); return }
            if try number.doubleValue(policy: .rounded, meter: &meter, chargesOutput: false) != 0 { return }
        } catch let failure as JSONFailure where failure.category == .conversion {}
        throw Self.failure(.numberBeyondBinary64, offset)
    }
}
