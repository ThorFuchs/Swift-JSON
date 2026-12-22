// SPDX-License-Identifier: Apache-2.0
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// The required numeric fidelity when projecting an exact decimal.
public enum JSONNumberConversionPolicy: Sendable {
    /// Require mathematical equality with the finite target representation.
    case exact
    /// Allow finite rounding within the target representation; overflow still fails.
    case rounded
}
/// The decimal spelling used when writing an exact number.
public enum JSONNumberTextStyle: Sendable {
    /// Plain decimal notation (`0.1`, `100`, `2.5`) with the ECMAScript layout:
    /// an exponent (`1e+22`, `1.5e-7`) only beyond 21 integer digits or below 10^-6.
    /// One spelling per value; zero is `0`.
    case normalized
    /// Use the original admitted lexeme when available, otherwise normalized text.
    case preserved
}

extension JSONNumber {
    /// Renders the exact number; zero expansion is bounded by the 21-digit layout rule.
    ///
    /// Preserved style falls back to normalized spelling when there is no original lexeme.
    /// - Returns: Admitted numeric text.
    /// - Throws: Resource or configuration failure, or cancellation.
    ///
    /// - Parameters:
    ///   - style: The requested rendering or output format.
    ///   - limits: Finite inclusive capacities and work quotas for this call.
    public func numericText(style: JSONNumberTextStyle = .normalized, limits: JSONLimits = .balanced) throws -> String {
        var meter = try JSONWorkMeter(limits: limits, domain: .core)
        return try numericText(style: style, meter: &meter)
    }
    package func numericText(style: JSONNumberTextStyle = .normalized, meter: inout JSONWorkMeter) throws -> String {
        var output: [UInt8] = []
        func append(_ byte: UInt8, meter: inout JSONWorkMeter) throws {
            try meter.work(subsystem: .numericWorkUnits)
            try meter.charge(.outputBytes); try meter.retain(1); output.append(byte)
        }
        if style == .preserved, let lexeme = originalLexeme {
            for byte in lexeme.utf8 { try append(byte, meter: &meter) }
        } else {
            var spelled: [UInt8] = []
            appendNormalized(to: &spelled)
            for byte in spelled { try append(byte, meter: &meter) }
        }
        // The result String and its construction buffer overlap until this call returns.
        try meter.work(UInt64(output.count), subsystem: .numericWorkUnits)
        try meter.retain(UInt64(output.count)); try meter.checkpoint()
        let result = String(decoding: output, as: UTF8.self)
        try meter.checkpoint(); try meter.release(UInt64(output.count))
        return result
    }
    /// Converts the mathematical value exactly to a fixed-width integer.
    ///
    /// - Returns: An integral, in-range result.
    /// - Throws: Inexact conversion for fractions, sign mismatch or overflow; resource failure or cancellation.
    ///
    /// - Parameters:
    ///   - type: The target Swift type.
    ///   - limits: Finite inclusive capacities and work quotas for this call.
    public func integer<T: FixedWidthInteger>(as type: T.Type, limits: JSONLimits = .balanced) throws -> T {
        var meter = try JSONWorkMeter(limits: limits, domain: .core)
        return try integer(as: type, meter: &meter)
    }
    package func integer<T: FixedWidthInteger>(as type: T.Type, meter: inout JSONWorkMeter) throws -> T {
        // Inline coefficient with a small exponent: one multiplication and one bulk charge
        // of the units the digit loop below would charge, when they fit every quota.
        // Anything else (overflow, quotas near their limit) takes the digit loop.
        if let s = small, s.exponent >= 0, s.exponent < 20, !s.negative || T.isSigned {
            let digits = UInt64(s.digitCount)
            let units = s.coefficient == 0 ? digits : digits &+ UInt64(s.exponent)
            let (scaled, overflow) = s.coefficient.multipliedReportingOverflow(by: JSONNumberTables.powersOfTen[Int(s.exponent)])
            if !overflow, let magnitude = T.Magnitude(exactly: scaled),
               units <= JSONBufferHeadroom.of(meter, .numericWorkUnits), units <= JSONBufferHeadroom.of(meter, .workUnits) {
                try meter.work(units, subsystem: .numericWorkUnits)
                if s.negative {
                    guard magnitude <= T.min.magnitude else { throw JSONFailure(.conversion, code: .inexactConversion) }
                    return 0 &- T(truncatingIfNeeded: magnitude)
                }
                guard let value = T(exactly: magnitude) else { throw JSONFailure(.conversion, code: .inexactConversion) }
                return value
            }
        }
        let c = components
        guard c.exponent >= 0, !c.negative || T.isSigned else { throw JSONFailure(.conversion, code: .inexactConversion) }
        var magnitude: T.Magnitude = 0
        func append(_ digit: UInt8, meter: inout JSONWorkMeter) throws {
            try meter.work(subsystem: .numericWorkUnits)
            let (scaled, overflow1) = magnitude.multipliedReportingOverflow(by: 10)
            let (sum, overflow2) = scaled.addingReportingOverflow(T.Magnitude(digit))
            guard !overflow1 && !overflow2 else { throw JSONFailure(.conversion, code: .inexactConversion) }
            magnitude = sum
        }
        for digit in c.digits { try append(digit, meter: &meter) }
        // A nonzero magnitude fails at the machine integer boundary, without dense expansion.
        if magnitude != 0 { for _ in 0..<c.exponent { try append(0, meter: &meter) } }
        if c.negative {
            guard magnitude <= T.min.magnitude else { throw JSONFailure(.conversion, code: .inexactConversion) }
            return 0 &- T(truncatingIfNeeded: magnitude)
        }
        guard let value = T(exactly: magnitude) else { throw JSONFailure(.conversion, code: .inexactConversion) }
        return value
    }
    /// Clinger's fast path for inline coefficients.
    ///
    /// When the coefficient and the power of ten are both exact in `T`, one IEEE
    /// multiplication or division gives the correctly rounded result, the same value
    /// that the text conversion produces. `exact` says whether that result equals the
    /// decimal; nil means the fast path cannot tell cheaply.
    /// - Returns: nil when the number is outside the fast path or `T` is not Float or Double.
    package func fastBinary<T: BinaryFloatingPoint>(_ type: T.Type) -> (value: T, exact: Bool?)? {
        guard let s = small else { return nil }
        if s.coefficient == 0 { return (0, true) }
        let maxPower: Int64, maxCoefficient: UInt64
        switch T.significandBitCount {
        case 52: maxPower = 22; maxCoefficient = 1 << 53
        case 23: maxPower = 10; maxCoefficient = 1 << 24
        default: return nil
        }
        var coefficient = s.coefficient, exponent = s.exponent
        guard coefficient <= maxCoefficient else {
            guard T.significandBitCount == 52, let value = Self.eiselLemire(s) else { return nil }
            return (T(value), nil)
        }
        // A large exponent with a short coefficient moves zeros into the coefficient.
        while exponent > maxPower {
            guard coefficient <= maxCoefficient / 10 else {
                guard T.significandBitCount == 52, let value = Self.eiselLemire(s) else { return nil }
                return (T(value), nil)
            }
            coefficient *= 10; exponent -= 1
        }
        guard exponent >= -maxPower else {
            guard T.significandBitCount == 52, let value = Self.eiselLemire(s) else { return nil }
            return (T(value), nil)
        }
        let power = T(JSONNumberTables.exactPowersOfTen[Int(exponent.magnitude)])
        var value: T
        let exact: Bool?
        if exponent >= 0 {
            value = T(coefficient) * power
            if exponent < JSONNumberTables.powersOfTen.count {
                let (product, overflow) = coefficient.multipliedReportingOverflow(by: JSONNumberTables.powersOfTen[Int(exponent)])
                exact = overflow ? nil : UInt64(exactly: value) == product
            } else { exact = nil }
        } else {
            value = T(coefficient) / power
            // coefficient / 10^k is a binary fraction exactly when 5^k divides it.
            exact = coefficient % JSONNumberTables.powersOfFive[Int(exponent.magnitude)] == 0
        }
        if s.negative { value = -value }
        return (value, exact)
    }
    /// The Eisel-Lemire algorithm for binary64 (Lemire, "Number Parsing at a Gigabyte
    /// per Second", 2021; Mushtak and Lemire, "Fast Number Parsing Without Fallback", 2023).
    ///
    /// A 128-bit product of the normalized coefficient and a truncated power of five
    /// determines the correctly rounded result for every coefficient below 10^19.
    /// The rare ambiguous product that the first paper sent to a fallback still
    /// returns nil here, so the text conversion decides it.
    /// - Returns: The correctly rounded value, or nil to use the text conversion.
    package static func eiselLemire(_ s: SmallDecimal) -> Double? {
        let w = s.coefficient
        guard w != 0 else { return s.negative ? -0.0 : 0.0 }
        guard s.exponent >= Int64(JSONNumberTables.smallestPowerOfFive) else { return s.negative ? -0.0 : 0.0 }
        guard s.exponent <= Int64(JSONNumberTables.largestPowerOfFive) else { return nil }
        let q = Int(s.exponent)
        let leadingZeros = w.leadingZeroBitCount
        let normalized = w << leadingZeros
        let index = 2 * (q - JSONNumberTables.smallestPowerOfFive)
        let table = JSONNumberTables.powersOfFive128
        var (high, low) = normalized.multipliedFullWidth(by: table[index])
        let precisionMask: UInt64 = UInt64.max >> 55
        if high & precisionMask == precisionMask {
            let second = normalized.multipliedFullWidth(by: table[index + 1]).high
            let (sum, carry) = low.addingReportingOverflow(second)
            low = sum
            if carry { high &+= 1 }
        }
        if low == UInt64.max && (q < -27 || q > 55) { return nil }
        let upperBit = Int(high >> 63)
        var mantissa = high >> (upperBit + 64 - 52 - 3)
        var power2 = (((152_170 + 65_536) * q) >> 16) + 63 + upperBit - leadingZeros + 1023
        if power2 <= 0 {
            // Subnormal or zero.
            guard -power2 + 1 < 64 else { return s.negative ? -0.0 : 0.0 }
            mantissa >>= UInt64(-power2 + 1)
            mantissa += mantissa & 1
            mantissa >>= 1
            power2 = mantissa < (UInt64(1) << 52) ? 0 : 1
            let bits = (s.negative ? UInt64(1) << 63 : 0) | UInt64(power2) << 52 | (mantissa & ((UInt64(1) << 52) - 1))
            return Double(bitPattern: bits)
        }
        // A product exactly halfway between two doubles rounds to even.
        if low <= 1 && q >= -4 && q <= 23 && mantissa & 3 == 1 {
            if mantissa << (upperBit + 64 - 52 - 3) == high { mantissa &= ~UInt64(1) }
        }
        mantissa += mantissa & 1
        mantissa >>= 1
        if mantissa >= UInt64(2) << 52 { mantissa = UInt64(1) << 52; power2 += 1 }
        mantissa &= ~(UInt64(1) << 52)
        guard power2 < 0x7ff else { return nil }
        let bits = (s.negative ? UInt64(1) << 63 : 0) | UInt64(power2) << 52 | mantissa
        return Double(bitPattern: bits)
    }
    /// A binary64 rounding midpoint has a finite decimal coefficient of at most
    /// 769 digits: a <=54-bit integer times 5^1075. Keeping 800 significant
    /// digits and a nonzero sticky digit preserves which side of every midpoint
    /// the original exact decimal occupies. Binary32's midpoint bound is smaller.
    /// The system converter therefore sees <=822 bytes, independent of input size.
    /// Canonical writing passes `chargesOutput: false`: this text is scratch, not output.
    package func binaryConversionText(meter: inout JSONWorkMeter, chargesOutput: Bool = true) throws -> String {
        let c = components
        let kept = min(800,c.digits.count), shortened = c.digits.count > kept
        let coefficientCount = kept + (shortened ? 1 : 0)
        let adjustment = Int64(c.digits.count - coefficientCount)
        let (exponent,overflow) = c.exponent.addingReportingOverflow(adjustment)
        guard !overflow else { throw JSONFailure(.resource,code: .counterOverflow) }
        var output: [UInt8] = []
        func append(_ byte: UInt8,meter: inout JSONWorkMeter) throws {
            try meter.work(subsystem: .numericWorkUnits); if chargesOutput { try meter.charge(.outputBytes) }
            try meter.retain(1); output.append(byte)
        }
        if c.negative { try append(45,meter: &meter) }
        for (i,digit) in c.digits.enumerated() {
            try meter.work(subsystem: .numericWorkUnits)
            if i < kept { try append(digit+48,meter: &meter) }
        }
        // Normalized coefficients end in a nonzero digit, so a discarded tail
        // is strictly positive. A sticky 1 preserves that fact without rounding.
        if shortened { try append(49,meter: &meter) }
        if exponent != 0 {
            try append(101,meter: &meter)
            for byte in String(exponent).utf8 { try append(byte,meter: &meter) }
        }
        try meter.work(UInt64(output.count), subsystem: .numericWorkUnits)
        try meter.retain(UInt64(output.count)); try meter.checkpoint()
        let text = String(decoding: output,as: UTF8.self)
        try meter.checkpoint(); try meter.release(UInt64(output.count))
        return text
    }
    /// Constructs the exact decimal meaning of Swift's round-trip rendering of a finite Double.
    ///
    /// This does not recover an earlier JSON token or the exact mathematical value of
    /// the binary floating-point representation; it adopts Swift's round-trip text.
    /// - Returns: An admitted exact decimal.
    /// - Throws: Inexact conversion for NaN/infinity, resource failure or cancellation.
    ///
    /// - Parameters:
    ///   - value: The finite binary64 value whose Swift round-trip text to parse.
    ///   - limits: Finite inclusive capacities and work quotas for this call.
    public static func fromFiniteDouble(_ value: Double, limits: JSONLimits = .balanced) throws -> Self {
        guard value.isFinite else { throw JSONFailure(.conversion, code: .inexactConversion) }
        return try Self(parsing: String(value), limits: limits).markedFloatingPoint
    }
    /// Projects the decimal to a finite Double under the selected fidelity policy.
    ///
    /// Exact mode proves mathematical equality; decimal 0.1 therefore fails in exact mode.
    /// - Returns: A finite binary64 value.
    /// - Throws: Inexact or overflowing conversion, resource failure or cancellation.
    ///
    /// - Parameters:
    ///   - policy: The required exact or finite-rounded conversion fidelity.
    ///   - limits: Finite inclusive capacities and work quotas for this call.
    public func doubleValue(policy: JSONNumberConversionPolicy = .exact, limits: JSONLimits = .balanced) throws -> Double {
        var meter = try JSONWorkMeter(limits: limits, domain: .core)
        return try doubleValue(policy: policy, meter: &meter)
    }
    package func doubleValue(policy: JSONNumberConversionPolicy, meter: inout JSONWorkMeter, chargesOutput: Bool = true) throws -> Double {
        if let fast = fastBinary(Double.self) {
            try meter.work(subsystem: .numericWorkUnits)
            switch (policy, fast.exact) {
            case (.rounded, _), (.exact, true?): return fast.value
            case (.exact, false?): throw JSONFailure(.conversion, code: .inexactConversion)
            case (.exact, nil): break
            }
        }
        return try doubleValueByText(policy: policy, meter: &meter, chargesOutput: chargesOutput)
    }
    /// The general conversion through bounded decimal text; also the reference for the fast path.
    package func doubleValueByText(policy: JSONNumberConversionPolicy, meter: inout JSONWorkMeter, chargesOutput: Bool = true) throws -> Double {
        let text = try binaryConversionText(meter: &meter, chargesOutput: chargesOutput)
        try meter.checkpoint()
        guard let value = Double(text), value.isFinite else { throw JSONFailure(.conversion, code: .inexactConversion) }
        try meter.checkpoint()
        if policy == .exact {
            let binary = try Self.exactBinary(value, meter: &meter)
            guard try compare(to: binary, meter: &meter) == .orderedSame else {
                throw JSONFailure(.conversion, code: .inexactConversion)
            }
        }
        return value
    }
    /// Projects the decimal to Foundation Decimal under the selected fidelity policy.
    ///
    /// The fixed precision and exponent range remain bounded in either policy.
    /// - Returns: A finite Decimal; exact mode verifies equality by native decimal comparison.
    /// - Throws: Range/precision failure, resource failure or cancellation.
    ///
    /// - Parameters:
    ///   - policy: The required exact or finite-rounded conversion fidelity.
    ///   - limits: Finite inclusive capacities and work quotas for this call.
    public func decimalValue(policy: JSONNumberConversionPolicy = .exact, limits: JSONLimits = .balanced) throws -> Decimal {
        var meter = try JSONWorkMeter(limits: limits, domain: .core)
        return try decimalValue(policy: policy, meter: &meter)
    }
    package func decimalValue(policy: JSONNumberConversionPolicy, meter: inout JSONWorkMeter) throws -> Decimal {
        let c = components
        guard c.digits.count <= 39, c.exponent >= -128, c.exponent <= 165 else {
            throw JSONFailure(.conversion, code: .inexactConversion)
        }
        let text = try numericText(meter: &meter)
        guard var decimal = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")), !decimal.isNaN else {
            throw JSONFailure(.conversion, code: .inexactConversion)
        }
        if policy == .exact {
            // Decimal is fixed precision/exponent. Reserve a conservative 256-byte foreign
            // formatting result before the synchronous bridge; native parsing is still exact.
            try meter.retain(256); try meter.checkpoint()
            let description = JSONDecimalBridge.text(&decimal)
            try meter.checkpoint()
            let admitted = try Self.parse(description.utf8,meter: &meter)
            try meter.release(256)
            guard try compare(to: admitted, meter: &meter) == .orderedSame else {
                throw JSONFailure(.conversion, code: .inexactConversion)
            }
        }
        return decimal
    }
    package static func exactBinary(_ value: Double, meter: inout JSONWorkMeter) throws -> Self {
        if value == 0 { return Self(integer: 0) }
        let bits = value.bitPattern
        let exponentBits = Int((bits >> 52) & 0x7ff)
        let fraction = bits & ((UInt64(1) << 52) - 1)
        let significand = exponentBits == 0 ? fraction : fraction | (UInt64(1) << 52)
        let binaryExponent = exponentBits == 0 ? -1074 : exponentBits - 1023 - 52
        var digits = Array(String(significand).utf8.reversed().map { $0 - 48 })
        try meter.retain(UInt64(digits.count))
        let multiplier: UInt8 = binaryExponent < 0 ? 5 : 2
        for _ in 0..<abs(binaryExponent) {
            var carry: UInt8 = 0
            for index in digits.indices {
                try meter.work(subsystem: .numericWorkUnits)
                let product = digits[index] * multiplier + carry
                digits[index] = product % 10; carry = product / 10
            }
            if carry != 0 { try meter.retain(1); digits.append(carry) }
        }
        var exponent = Int64(min(binaryExponent, 0))
        var first = 0
        while first < digits.count - 1 && digits[first] == 0 {
            try meter.work(subsystem: .numericWorkUnits); first += 1; exponent += 1
        }
        var coefficient: [UInt8] = []
        for digit in digits[first...].reversed() {
            try meter.work(subsystem: .numericWorkUnits); try meter.retain(1); coefficient.append(digit)
        }
        return Self(components: .init(negative: bits >> 63 != 0, digits: coefficient, exponent: exponent))
    }
    package func compare(to other: Self, meter: inout JSONWorkMeter) throws -> ComparisonResult {
        let a = components, b = other.components
        try meter.work(subsystem: .numericWorkUnits)
        if a.isZero && b.isZero { return .orderedSame }
        if a.negative != b.negative { return a.negative ? .orderedAscending : .orderedDescending }
        var result: ComparisonResult = .orderedSame
        if a.isZero { result = .orderedAscending }
        else if b.isZero { result = .orderedDescending }
        else {
            let (aOrder, ao) = a.exponent.addingReportingOverflow(Int64(a.digits.count))
            let (bOrder, bo) = b.exponent.addingReportingOverflow(Int64(b.digits.count))
            guard !ao && !bo else { throw JSONFailure(.resource, code: .counterOverflow) }
            if aOrder != bOrder { result = aOrder < bOrder ? .orderedAscending : .orderedDescending }
            else {
                for index in 0..<max(a.digits.count, b.digits.count) {
                    try meter.work(subsystem: .numericWorkUnits)
                    let l = index < a.digits.count ? a.digits[index] : 0
                    let r = index < b.digits.count ? b.digits[index] : 0
                    if l != r { result = l < r ? .orderedAscending : .orderedDescending; break }
                }
            }
        }
        if a.negative {
            if result == .orderedAscending { return .orderedDescending }
            if result == .orderedDescending { return .orderedAscending }
        }
        return result
    }
}

/// Narrow Foundation Decimal interoperability, outside the exact arithmetic authority.
/// The pointer addresses one live stack value for the duration of a synchronous read-only
/// NSDecimalString call; it is neither stored nor returned and never crosses await.
package enum JSONDecimalBridge {
    package static func text(_ value: inout Decimal) -> String {
        #if canImport(FoundationEssentials)
        // swift-foundation's description is NSDecimalString's POSIX spelling.
        value.description
        #else
        unsafe NSDecimalString(&value,Locale(identifier: "en_US_POSIX"))
        #endif
    }
}

/// Exact constants for the fast conversion paths.
package enum JSONNumberTables {
    /// 10^0 ... 10^22, each exact in binary64.
    package static let exactPowersOfTen: [Double] = [
        1e0, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7, 1e8, 1e9, 1e10, 1e11,
        1e12, 1e13, 1e14, 1e15, 1e16, 1e17, 1e18, 1e19, 1e20, 1e21, 1e22,
    ]
    /// 10^0 ... 10^19.
    package static let powersOfTen: [UInt64] = (0...19).map { k in (0..<k).reduce(UInt64(1)) { r, _ in r * 10 } }
    /// 5^0 ... 5^27.
    package static let powersOfFive: [UInt64] = (0...27).map { k in (0..<k).reduce(UInt64(1)) { r, _ in r * 5 } }
}
