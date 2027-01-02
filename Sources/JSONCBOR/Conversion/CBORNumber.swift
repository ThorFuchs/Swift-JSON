// SPDX-License-Identifier: Apache-2.0
// Original implementation of the number tags of RFC 8949, sections 3.4.3 and 3.4.4.
import JSON

/// Big integers: a non-negative number as big-endian bytes, negated by the tag.
enum CBORBignum {
    /// The preferred form of a tagged big integer when that differs, else nil.
    static func preferred(_ tag: CBORTag, _ content: CBOR) -> CBOR? {
        guard tag == .positiveBignum || tag == .negativeBignum, case .bytes(let bytes) = content else { return nil }
        let significant = bytes.drop { $0 == 0 }
        if significant.count <= 8 {
            return .integer(CBORInteger(isNegative: tag == .negativeBignum, argument: significant.reduce(0) { $0 << 8 | UInt64($1) }))
        }
        return significant.count == bytes.count ? nil : .tagged(tag, .bytes([UInt8](significant)))
    }
    static func isPreferred(_ tag: CBORTag, _ content: CBOR) -> Bool { preferred(tag, content) == nil }

    /// An integer of any size: plain when CBOR's own range holds it, else tagged.
    /// `digits` are decimal, followed by `zeros` zeros.
    static func item(negative: Bool, digits: [UInt8], zeros: Int, meter: inout JSONWorkMeter) throws -> CBOR {
        // Base 2^32, least significant limb first, fed nine decimal digits at a time.
        var limbs: [UInt32] = []
        let count = digits.count + zeros
        try meter.retain(UInt64(count))
        var index = 0
        while index < count {
            let width = (count - index - 1) % 9 + 1
            var chunk: UInt64 = 0, scale: UInt64 = 1
            for position in index..<(index + width) {
                chunk = chunk * 10 + UInt64(position < digits.count ? digits[position] : 0); scale *= 10
            }
            index += width
            try multiply(&limbs, by: scale, adding: chunk, meter: &meter)
        }
        // The tag for negative numbers, like a negative integer, stores -1 - n.
        if negative {
            var position = 0
            while position < limbs.count, limbs[position] == 0 { limbs[position] = .max; position += 1 }
            if position < limbs.count { limbs[position] -= 1 }
        }
        let bytes = limbs.reversed().flatMap { limb in stride(from: 24, through: 0, by: -8).map { UInt8(truncatingIfNeeded: limb >> UInt32($0)) } }
        let tagged = (tag: negative ? CBORTag.negativeBignum : .positiveBignum, content: CBOR.bytes(bytes))
        return preferred(tagged.tag, tagged.content) ?? .tagged(tagged.tag, tagged.content)
    }
    private static func multiply(_ limbs: inout [UInt32], by factor: UInt64, adding addend: UInt64, meter: inout JSONWorkMeter) throws {
        try meter.work(UInt64(limbs.count) + 1, subsystem: .numericWorkUnits)
        var carry = addend
        for index in limbs.indices {
            let product = UInt64(limbs[index]) * factor + carry
            limbs[index] = UInt32(truncatingIfNeeded: product); carry = product >> 32
        }
        if carry > 0 { limbs.append(UInt32(carry)) }
    }
}

/// A non-negative integer in base 10^9, least significant limb first.
private struct DecimalMagnitude {
    private var limbs: [UInt32] = []
    private static let base: UInt64 = 1_000_000_000
    init() {}
    /// `self = self * factor + addend`; both below 2^32.
    mutating func multiply(by factor: UInt64, adding addend: UInt64, meter: inout JSONWorkMeter) throws {
        try meter.work(UInt64(limbs.count) + 1, subsystem: .numericWorkUnits)
        var carry = addend
        for index in limbs.indices {
            let product = UInt64(limbs[index]) * factor + carry
            limbs[index] = UInt32(product % Self.base); carry = product / Self.base
        }
        while carry > 0 { limbs.append(UInt32(carry % Self.base)); carry /= Self.base }
        try meter.require(.numberDigits, UInt64(max(0, limbs.count - 1)) * 9)
    }
    mutating func multiply(byPower exponent: Int, of base: UInt64, step: Int, meter: inout JSONWorkMeter) throws {
        var rest = exponent
        while rest > 0 {
            let count = min(rest, step)
            try multiply(by: (0..<count).reduce(1) { result, _ in result * base }, adding: 0, meter: &meter)
            rest -= count
        }
    }
    /// The decimal digits without leading zeros, `[0]` for zero.
    var digits: [UInt8] {
        var digits: [UInt8] = []
        for limb in limbs.reversed() {
            var rest = limb, group: [UInt8] = []
            for _ in 0..<9 { group.append(UInt8(rest % 10)); rest /= 10 }
            digits.append(contentsOf: group.reversed())
        }
        let significant = digits.drop { $0 == 0 }
        return significant.isEmpty ? [0] : [UInt8](significant)
    }
}

extension CBOR {
    /// The exact number this item stands for, or nil when it is not a finite number.
    ///
    /// ```swift
    /// let price: CBOR = .tagged(.decimalFraction, [-2, 27315])
    /// price.number     // 273.15
    /// ```
    ///
    /// Integers, big integers (tags 2 and 3), decimal fractions (tag 4) and bigfloats
    /// (tag 5) are exact. A floating-point value gives the shortest decimal that reads
    /// back as the same `Double`, as it does in `JSON`. The value is nil as well when
    /// writing it out in decimal would exceed the `offline` limits; use
    /// ``exactNumber(limits:)`` to choose limits and to learn the reason.
    public var number: JSONNumber? { try? exactNumber(limits: .offline) }
    /// The exact number this item stands for.
    ///
    /// - Parameter limits: Finite limits, above all for the digits and the exponent.
    /// - Returns: The number, as described for ``number``.
    /// - Throws: `JSONFailure` when the item is not a finite number, for an exceeded limit or cancellation.
    public func exactNumber(limits: JSONLimits = .balanced) throws(JSONFailure) -> JSONNumber {
        try JSONFailure.typed {
            var meter = try JSONWorkMeter(limits: limits, domain: .cbor)
            guard let number = try exactNumber(meter: &meter) else {
                if case .float = self { throw JSONFailure(.conversion, code: .unrepresentableFloat) }
                throw JSONFailure(.typeMismatch, code: .wrongKind)
            }
            return number
        }
    }
    /// Nil for anything but a finite number, malformed content of a number tag included.
    package func exactNumber(meter: inout JSONWorkMeter) throws -> JSONNumber? {
        try meter.work(subsystem: .numericWorkUnits)
        switch self {
        case .integer(let integer): return JSONNumber(integer: integer.value)
        case .float(let value):
            guard value.isFinite else { return nil }
            if value != 0 || value.sign == .plus, let small = SmallDecimal(shortest: value) {
                return JSONNumber(small: small, floatingPoint: true)
            }
            return try JSONNumber.unadmitted(value.description, meter: &meter).markedFloatingPoint
        case .tagged(.selfDescribedCBOR, let content): return try content.exactNumber(meter: &meter)
        case .tagged(let tag, let content):
            switch tag {
            case .positiveBignum, .negativeBignum:
                guard let (negative, magnitude) = try Self.magnitude(self, meter: &meter) else { return nil }
                return try Self.number(negative, magnitude, exponent: 0, meter: &meter)
            case .decimalFraction, .bigfloat:
                guard case .array(let parts) = content, parts.count == 2, case .integer(let exponent) = parts[0],
                      case (let negative, var magnitude)? = try Self.magnitude(parts[1], meter: &meter) else { return nil }
                if magnitude.digits == [0] { return 0 }
                if tag == .decimalFraction {
                    try Self.require(.absoluteExponent, exponent, meter: &meter)
                    return try Self.number(negative, magnitude, exponent: Int64(exponent.value), meter: &meter)
                }
                // m * 2^e has about 0.3 e digits more; m * 2^-e is m * 5^e / 10^e.
                let power = exponent.value.magnitude
                guard power <= UInt128(meter.limits[.numberDigits]) * 4 else {
                    try meter.require(.numberDigits, UInt64(clamping: power)); return nil
                }
                if exponent.isNegative { try magnitude.multiply(byPower: Int(power), of: 5, step: 13, meter: &meter) }
                else { try magnitude.multiply(byPower: Int(power), of: 2, step: 31, meter: &meter) }
                return try Self.number(negative, magnitude, exponent: exponent.isNegative ? -Int64(power) : 0, meter: &meter)
            default: return nil
            }
        default: return nil
        }
    }
    private static func require(_ metric: JSONResourceMetric, _ integer: CBORInteger, meter: inout JSONWorkMeter) throws {
        try meter.require(metric, UInt64(clamping: integer.value.magnitude))
    }
    /// The sign and magnitude of an integer or big integer; nil for other items.
    private static func magnitude(_ item: CBOR, meter: inout JSONWorkMeter) throws -> (Bool, DecimalMagnitude)? {
        let negative: Bool, bytes: [UInt8]
        switch item {
        case .integer(let integer):
            negative = integer.isNegative
            bytes = stride(from: 56, through: 0, by: -8).map { UInt8(truncatingIfNeeded: integer.argument >> UInt64($0)) }
        case .tagged(.positiveBignum, .bytes(let content)): negative = false; bytes = content
        case .tagged(.negativeBignum, .bytes(let content)): negative = true; bytes = content
        default: return nil
        }
        let significant = bytes.drop { $0 == 0 }
        try meter.work(UInt64(bytes.count))
        // n bytes need more than 2.4 (n - 1) decimal digits: refuse before the quadratic part.
        try meter.require(.numberDigits, UInt64(max(0, significant.count - 1)) * 12 / 5)
        var magnitude = DecimalMagnitude()
        for byte in significant { try magnitude.multiply(by: 256, adding: UInt64(byte), meter: &meter) }
        if negative { try magnitude.multiply(by: 1, adding: 1, meter: &meter) }
        return (negative, magnitude)
    }
    private static func number(_ negative: Bool, _ magnitude: DecimalMagnitude, exponent: Int64, meter: inout JSONWorkMeter) throws -> JSONNumber {
        var digits = magnitude.digits, exponent = exponent
        guard digits != [0] else { return 0 }
        try meter.require(.numberDigits, UInt64(digits.count))
        try meter.work(UInt64(digits.count), subsystem: .numericWorkUnits); try meter.retain(UInt64(digits.count))
        while digits.last == 0 { digits.removeLast(); exponent += 1 }
        try meter.require(.absoluteExponent, exponent.magnitude)
        return JSONNumber(components: .init(negative: negative, digits: digits, exponent: exponent))
    }
    /// A decimal fraction (tag 4) with exactly this value.
    ///
    /// Use it for formats that ask for decimal fractions. Converting `JSON` with
    /// ``init(_:options:)`` prefers integers and floating-point values where they suffice.
    ///
    /// - Parameters:
    ///   - number: The exact number.
    ///   - limits: Finite limits for the conversion.
    /// - Returns: The tagged array of exponent and mantissa, with the smallest mantissa.
    /// - Throws: `JSONFailure` for an exceeded limit or cancellation.
    public static func decimalFraction(_ number: JSONNumber, limits: JSONLimits = .balanced) throws(JSONFailure) -> CBOR {
        try JSONFailure.typed {
            var meter = try JSONWorkMeter(limits: limits, domain: .cbor)
            return try decimalFraction(number, meter: &meter)
        }
    }
    static func decimalFraction(_ number: JSONNumber, meter: inout JSONWorkMeter) throws -> CBOR {
        let parts = number.components
        try admit(parts, meter: &meter)
        let mantissa = try CBORBignum.item(negative: parts.negative, digits: parts.digits, zeros: 0, meter: &meter)
        return .tagged(.decimalFraction, .array([.integer(CBORInteger(parts.exponent)), mantissa]))
    }
    private static func admit(_ parts: DecimalComponents, meter: inout JSONWorkMeter) throws {
        try meter.require(.numberDigits, UInt64(parts.digits.count))
        try meter.require(.absoluteExponent, parts.exponent.magnitude)
        try meter.work(UInt64(parts.digits.count), subsystem: .numericWorkUnits)
    }
    /// Integers with more trailing zeros than this are not written out as big integers.
    private static let longestZeroRun: Int64 = 64
    /// The item for a JSON number; it depends on the value alone, never on its spelling.
    static func item(_ number: JSONNumber, policy: CBORFromJSONOptions.NumberPolicy, meter: inout JSONWorkMeter) throws -> CBOR {
        if number.isZero { return 0 }
        if number.isInteger, number.normalizedExponent <= longestZeroRun {
            let parts = number.components
            // CBOR's own integers have at most 20 digits; more need a tag.
            if policy == .exact || parts.digits.count + Int(parts.exponent) <= 20 {
                try admit(parts, meter: &meter)
                let item = try CBORBignum.item(negative: parts.negative, digits: parts.digits, zeros: Int(parts.exponent), meter: &meter)
                if policy == .exact { return item }
                if case .integer = item { return item }
            }
        }
        func rounded(meter: inout JSONWorkMeter) throws -> CBOR {
            .float(try number.doubleValue(policy: .rounded, meter: &meter, chargesOutput: false))
        }
        if policy == .rounded { return try rounded(meter: &meter) }
        do {
            try JSONInteroperability(numbers: .binary64).admit(number: number, meter: &meter)
        } catch let failure as JSONFailure where failure.code == .numberBeyondBinary64 {
            guard policy == .exact else { throw failure }
            return try decimalFraction(number, meter: &meter)
        }
        return try rounded(meter: &meter)
    }
}
