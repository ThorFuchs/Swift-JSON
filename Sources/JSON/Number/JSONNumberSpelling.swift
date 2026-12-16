// SPDX-License-Identifier: Apache-2.0
// The normalized spelling of an exact decimal (2.0): ECMAScript Number::toString
// layout applied to the decimal's own digits. With k significant digits and the
// decimal point after n of them:
//   k <= n <= 21    digits, then n - k zeros          100, 1230
//   0 < n <= 21     digits with a point inside        2.5, 73.125
//   -6 < n <= 0     "0.", -n zeros, digits            0.1, 0.000001
//   otherwise       d[.ddd]e(+|-)|n - 1|              1e+22, 1.5e-7
// The value is unchanged; only the layout differs from 1.x, which always wrote
// digits followed by an exponent (1e-1, 1e2).

extension JSONNumber {
    /// The digits and exponent the normalized spelling is laid out from.
    private var spellingParts: (negative: Bool, digits: [UInt8], exponent: Int64) {
        if let s = small {
            var digits: [UInt8] = []
            digits.reserveCapacity(SmallDecimal.maxDigits)
            s.appendDigits(to: &digits)
            return (s.negative, digits, s.exponent)
        }
        let c = components
        return (c.negative, c.digits.map { $0 &+ 48 }, c.exponent)
    }
    /// Appends the normalized spelling as ASCII bytes.
    package func appendNormalized(to bytes: inout [UInt8]) {
        if let s = small { Self.appendNormalized(s, to: &bytes); return }
        let (negative, digits, exponent) = spellingParts
        Self.layout(negative: negative, asciiDigits: digits, exponent: exponent, into: &bytes)
    }
    /// The layout of `layout(negative:asciiDigits:exponent:into:)` for an inline decimal,
    /// written without a digit array: the coefficient's ASCII digits are computed in
    /// registers and appended as runs.
    private static func appendNormalized(_ s: SmallDecimal, to bytes: inout [UInt8]) {
        if s.coefficient == 0 { bytes.append(48); return }
        if s.negative { bytes.append(45) }
        let digits = JSONASCIIDigits(s.coefficient)
        let k = digits.count, e = s.exponent
        let (n64, overflow) = e.addingReportingOverflow(Int64(k))
        if !overflow && -6 < n64 && n64 <= 21 {
            let n = Int(n64)
            if k <= n {                       // 100, 1230
                digits.append(to: &bytes)
                if n > k { bytes.append(contentsOf: repeatElement(48, count: n - k)) }
            } else if n > 0 {                 // 2.5
                digits.prefix(n).append(to: &bytes); bytes.append(46)
                digits.suffix(from: n).append(to: &bytes)
            } else {                          // 0.000001
                bytes.append(48); bytes.append(46)
                if n < 0 { bytes.append(contentsOf: repeatElement(48, count: -n)) }
                digits.append(to: &bytes)
            }
            return
        }
        // d[.ddd]e(+|-)|n - 1|
        digits.prefix(1).append(to: &bytes)
        if k > 1 { bytes.append(46); digits.suffix(from: 1).append(to: &bytes) }
        bytes.append(101)
        let (positive, magnitude) = scientificExponent(e, Int64(k))
        bytes.append(positive ? 43 : 45)
        JSONASCIIDigits(magnitude).append(to: &bytes)
    }
    /// The length of the normalized spelling, computed without building it.
    package var normalizedByteCount: UInt64 {
        let negative = isNegative ? UInt64(1) : 0
        if isZero { return 1 }
        let k = Int64(coefficientDigitCount), e = normalizedExponent
        let (n, overflow) = e.addingReportingOverflow(k)
        if !overflow && k <= n && n <= 21 { return negative + UInt64(n) }
        if !overflow && 0 < n && n <= 21 { return negative + UInt64(k) + 1 }
        if !overflow && -6 < n && n <= 0 { return negative + 2 + UInt64(-n) + UInt64(k) }
        let (_, magnitude) = Self.scientificExponent(e, k)
        return negative + UInt64(k) + (k > 1 ? 1 : 0) + 2 + UInt64(String(magnitude).utf8.count)
    }
    /// The sign and magnitude of n - 1 = e + (k - 1), without overflowing Int64.
    private static func scientificExponent(_ e: Int64, _ k: Int64) -> (positive: Bool, magnitude: UInt64) {
        let shift = UInt64(k - 1)
        if e >= 0 { return (true, e.magnitude + shift) }
        if e.magnitude > shift { return (false, e.magnitude - shift) }
        return (true, shift - e.magnitude)
    }
    package static func layout(negative: Bool, asciiDigits digits: [UInt8], exponent e: Int64, into bytes: inout [UInt8]) {
        if digits == [48] { bytes.append(48); return }
        if negative { bytes.append(45) }
        let k = Int64(digits.count)
        let (n, overflow) = e.addingReportingOverflow(k)
        if !overflow && k <= n && n <= 21 {
            bytes.append(contentsOf: digits)
            bytes.append(contentsOf: repeatElement(48, count: Int(n - k)))
        } else if !overflow && 0 < n && n <= 21 {
            bytes.append(contentsOf: digits[0..<Int(n)]); bytes.append(46); bytes.append(contentsOf: digits[Int(n)...])
        } else if !overflow && -6 < n && n <= 0 {
            bytes.append(48); bytes.append(46)
            bytes.append(contentsOf: repeatElement(48, count: Int(-n)))
            bytes.append(contentsOf: digits)
        } else {
            bytes.append(digits[0])
            if k > 1 { bytes.append(46); bytes.append(contentsOf: digits[1...]) }
            bytes.append(101)
            let (positive, magnitude) = scientificExponent(e, k)
            bytes.append(positive ? 43 : 45)
            bytes.append(contentsOf: String(magnitude).utf8)
        }
    }
}

/// The ASCII decimal digits of a value below 10^19, computed eight at a time with
/// SWAR arithmetic into three words and yielded as one appendable run.
///
/// The value is zero-padded to 24 digits; the run starts at its first significant digit.
package struct JSONASCIIDigits: Sequence, IteratorProtocol {
    private let high: UInt64, middle: UInt64, low: UInt64
    private var position: Int
    private let end: Int
    /// The number of significant digits (1 for zero).
    package var count: Int { end - position }
    package var underestimatedCount: Int { end - position }

    package init(_ value: UInt64) {
        assert(value < SmallDecimal.coefficientLimit)
        let count = SmallDecimal.decimalDigitCount(value)
        low = Self.eight(value % 100_000_000)
        middle = count > 8 ? Self.eight(value / 100_000_000 % 100_000_000) : 0
        high = count > 16 ? Self.eight(value / 10_000_000_000_000_000) : 0
        position = 24 - count; end = 24
    }
    private init(_ base: JSONASCIIDigits, position: Int, end: Int) {
        high = base.high; middle = base.middle; low = base.low
        self.position = position; self.end = end
    }
    /// The first `length` digits.
    package func prefix(_ length: Int) -> JSONASCIIDigits { .init(self, position: position, end: position + length) }
    /// The digits from offset `start` on.
    package func suffix(from start: Int) -> JSONASCIIDigits { .init(self, position: position + start, end: end) }

    /// Appends the run byte by byte: no generic sequence copy.
    @inline(__always)
    package func append(to bytes: inout [UInt8]) {
        var index = position
        while index < end {
            let word = index < 8 ? high : index < 16 ? middle : low
            bytes.append(UInt8(truncatingIfNeeded: word >> UInt64((index & 7) &* 8)))
            index &+= 1
        }
    }
    package mutating func next() -> UInt8? {
        guard position < end else { return nil }
        let word = position < 8 ? high : position < 16 ? middle : low
        let byte = UInt8(truncatingIfNeeded: word >> UInt64((position & 7) &* 8))
        position &+= 1
        return byte
    }
    /// Eight ASCII digits of `value` (below 10^8), the most significant in the low byte.
    @inline(__always)
    private static func eight(_ value: UInt64) -> UInt64 {
        // Split into 4-digit, then 2-digit, then 1-digit lanes; each quotient uses a
        // multiply-shift exact for the lane's range (x/100 for x < 43699, x/10 for x < 179).
        var v = value / 10_000 | (value % 10_000) << 32
        let hundreds = ((v &* 10_486) >> 20) & 0x0000_007F_0000_007F
        v = hundreds | (v &- hundreds &* 100) << 16
        let tens = ((v &* 103) >> 10) & 0x000F_000F_000F_000F
        v = tens | (v &- tens &* 10) << 8
        return v | 0x3030_3030_3030_3030
    }
}
