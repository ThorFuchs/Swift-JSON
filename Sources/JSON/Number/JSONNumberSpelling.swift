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
    /// written without a digit array: the spelling's length is reserved with zeros and
    /// the coefficient's digits are stored into it from the low end.
    private static func appendNormalized(_ s: SmallDecimal, to bytes: inout [UInt8]) {
        if s.coefficient == 0 { bytes.append(48); return }
        if s.negative { bytes.append(45) }
        let k = s.digitCount, e = s.exponent
        let (n64, overflow) = e.addingReportingOverflow(Int64(k))
        let start = bytes.count
        var c = s.coefficient
        /// Stores the k digits ending at `last`, skipping the point position `point`.
        @inline(__always) func fill(last: Int, point: Int) {
            var index = last
            for _ in 0..<k {
                if index == point { index -= 1 }
                bytes[index] = UInt8(truncatingIfNeeded: c % 10) &+ 48; c /= 10; index -= 1
            }
        }
        @inline(__always) func reserve(_ count: Int) { for _ in 0..<count { bytes.append(48) } }
        if !overflow && -6 < n64 && n64 <= 21 {
            let n = Int(n64)
            if k <= n {                       // 100, 1230
                reserve(n); fill(last: start + k - 1, point: -1)
            } else if n > 0 {                 // 2.5
                reserve(k + 1); bytes[start + n] = 46; fill(last: start + k, point: start + n)
            } else {                          // 0.000001
                reserve(2 - n + k); bytes[start + 1] = 46; fill(last: start + 1 - n + k, point: -1)
            }
            return
        }
        // d[.ddd]e(+|-)|n - 1|
        let mantissa = k > 1 ? k + 1 : 1
        reserve(mantissa)
        if k > 1 { bytes[start + 1] = 46 }
        fill(last: start + mantissa - 1, point: k > 1 ? start + 1 : -1)
        bytes.append(101)
        let (positive, magnitude) = scientificExponent(e, Int64(k))
        bytes.append(positive ? 43 : 45)
        var width = 1, m = magnitude
        while m >= 10 { m /= 10; width += 1 }
        let exponentStart = bytes.count
        reserve(width)
        m = magnitude
        for index in stride(from: exponentStart + width - 1, through: exponentStart, by: -1) {
            bytes[index] = UInt8(truncatingIfNeeded: m % 10) &+ 48; m /= 10
        }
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
