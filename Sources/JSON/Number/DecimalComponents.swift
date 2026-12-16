// SPDX-License-Identifier: Apache-2.0
/// Canonical coefficient digits, with no exponent-sized allocation.
package struct DecimalComponents: Sendable, Hashable {
    package let negative: Bool
    package let digits: [UInt8]
    package let exponent: Int64

    package init(negative: Bool, digits: [UInt8], exponent: Int64) {
        self.negative = negative; self.digits = digits; self.exponent = exponent
    }
    package static func integer<T: BinaryInteger>(_ value: T) -> Self {
        let text = String(value)
        var digits = text.utf8.filter { $0 != 45 }.map { $0 - 48 }
        var exponent: Int64 = 0
        while digits.count > 1 && digits.last == 0 { digits.removeLast(); exponent += 1 }
        return Self(negative: value < 0, digits: digits, exponent: exponent)
    }
    package var isZero: Bool { digits == [0] }
}

extension JSONNumber {
    /// Exact divisibility with sparse exponent iteration and bounded long division.
    package func isMultiple(of divisor: JSONNumber, meter: inout JSONWorkMeter) throws -> Bool {
        let a = components, b = divisor.components
        guard !b.isZero && !b.negative else { throw JSONFailure(.configuration, code: .invalidNumber) }
        if a.isZero { return true }
        let (shift, overflow) = a.exponent.subtractingReportingOverflow(b.exponent)
        guard !overflow else { throw JSONFailure(.resource, code: .counterOverflow) }
        if shift < 0 { return false }
        var remainder: [UInt8] = [0]
        try meter.retain(UInt64(b.digits.count) + 1)
        func consume(_ digit: UInt8, meter: inout JSONWorkMeter) throws {
            try meter.work(subsystem: .numericWorkUnits)
            if remainder == [0] { remainder[0] = digit } else { remainder.append(digit) }
            func atLeastDivisor(meter: inout JSONWorkMeter) throws -> Bool {
                if remainder.count != b.digits.count { return remainder.count > b.digits.count }
                for index in remainder.indices {
                    try meter.work(subsystem: .numericWorkUnits)
                    if remainder[index] != b.digits[index] { return remainder[index] > b.digits[index] }
                }
                return true
            }
            while try atLeastDivisor(meter: &meter) {
                var borrow: Int = 0
                for offset in 0..<remainder.count {
                    try meter.work(subsystem: .numericWorkUnits)
                    let index = remainder.count - 1 - offset
                    let subtrahend = offset < b.digits.count ? Int(b.digits[b.digits.count - 1 - offset]) : 0
                    var result = Int(remainder[index]) - subtrahend - borrow
                    borrow = result < 0 ? 1 : 0
                    if result < 0 { result += 10 }
                    remainder[index] = UInt8(result)
                }
                while remainder.count > 1 && remainder[0] == 0 {
                    try meter.work(UInt64(remainder.count), subsystem: .numericWorkUnits)
                    remainder.removeFirst()
                }
            }
        }
        for digit in a.digits { try consume(digit, meter: &meter) }
        for _ in 0..<shift {
            if remainder == [0] { break }
            try consume(0, meter: &meter)
        }
        try meter.release(UInt64(b.digits.count) + 1)
        return remainder == [0]
    }
}

/// A normalized decimal whose coefficient has at most 19 digits, stored inline.
///
/// The coefficient has no trailing zero digit; zero is `coefficient == 0`,
/// `negative == false`, `exponent == 0`. The value is `±coefficient × 10^exponent`.
package struct SmallDecimal: Sendable, Hashable {
    package static let maxDigits = 19
    /// 10^19: every inline coefficient is below it.
    package static let coefficientLimit: UInt64 = 10_000_000_000_000_000_000
    package static let zero = SmallDecimal(negative: false, coefficient: 0, exponent: 0)
    package let negative: Bool
    package let coefficient: UInt64
    package let exponent: Int64

    /// Expects a normalized coefficient (no trailing zero digit, at most 19 digits).
    package init(negative: Bool, coefficient: UInt64, exponent: Int64) {
        self.negative = negative; self.coefficient = coefficient; self.exponent = exponent
    }
    /// Normalizes `±magnitude × 10^exponent`; the exponent must leave room for the zeros removed.
    package init(negative: Bool, magnitude: UInt64, exponent: Int64) {
        guard magnitude != 0 else { self = .zero; return }
        var coefficient = magnitude, exponent = exponent
        while coefficient % 10 == 0 { coefficient /= 10; exponent += 1 }
        self.init(negative: negative, coefficient: coefficient, exponent: exponent)
    }
    /// The inline form of normalized components with at most 19 digits, else nil.
    package init?(normalized c: DecimalComponents) {
        guard !c.digits.isEmpty, c.digits.count <= Self.maxDigits else { return nil }
        if c.digits == [0] {
            guard !c.negative, c.exponent == 0 else { return nil }
            self = .zero; return
        }
        guard c.digits[0] != 0, c.digits[c.digits.count - 1] != 0 else { return nil }
        var coefficient: UInt64 = 0
        for digit in c.digits {
            guard digit <= 9 else { return nil }
            coefficient = coefficient * 10 + UInt64(digit)
        }
        self.init(negative: c.negative, coefficient: coefficient, exponent: c.exponent)
    }
    /// The number of decimal digits in the coefficient (1 for zero).
    package var digitCount: Int { Self.decimalDigitCount(coefficient) }
    /// The number of decimal digits of `value` (1 for zero).
    @inline(__always)
    package static func decimalDigitCount(_ value: UInt64) -> Int {
        // floor(log10(2^bits)) from the bit length, then one comparison corrects it.
        // Setting the low bit makes zero count as one digit and never crosses a power of ten.
        let value = value | 1
        let estimate = ((UInt64.bitWidth - value.leadingZeroBitCount) &* 1233) >> 12
        return value >= JSONNumberTables.powersOfTen[estimate] ? estimate + 1 : estimate
    }
    /// Appends the coefficient's ASCII digits.
    package func appendDigits(to bytes: inout [UInt8]) {
        let count = digitCount
        let base = bytes.count
        bytes.append(contentsOf: repeatElement(48, count: count))
        var rest = coefficient, index = base + count - 1
        while true {
            bytes[index] = UInt8(truncatingIfNeeded: rest % 10) &+ 48
            rest /= 10
            if rest == 0 { break }
            index -= 1
        }
    }
    package var components: DecimalComponents {
        var digits: [UInt8] = []
        digits.reserveCapacity(19)
        appendDigits(to: &digits)
        for index in digits.indices { digits[index] &-= 48 }
        return .init(negative: negative, digits: digits, exponent: exponent)
    }
}
