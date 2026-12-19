// SPDX-License-Identifier: Apache-2.0
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

public extension FixedWidthInteger {
    /// Projects an exact decimal into this integer type with checked range and sign.
    ///
    /// Delegates once to ``JSONNumber/integer(as:limits:)``; fractions and overflow
    /// throw instead of truncating, defaulting or wrapping.
    /// - Parameters:
    ///   - jsonNumber: The mathematical decimal to project.
    ///   - limits: Finite conversion limits forwarded unchanged.
    /// - Throws: Inexact conversion, resource or configuration failure, or cancellation.
    init(jsonNumber: JSONNumber, limits: JSONLimits = .balanced) throws {
        self = try jsonNumber.integer(as: Self.self, limits: limits)
    }
}

public extension Double {
    /// Projects an exact decimal into finite binary64 with an explicit fidelity policy.
    ///
    /// Delegates once to ``JSONNumber/doubleValue(policy:limits:)``. The default
    /// exact policy rejects decimal 0.1; rounded conversion requires caller opt-in.
    /// - Parameters:
    ///   - jsonNumber: The exact decimal value to project.
    ///   - policy: Require mathematical equality or allow finite rounding.
    ///   - limits: Finite conversion limits forwarded unchanged.
    /// - Throws: Inexact/overflowing conversion, resource or configuration failure, or cancellation.
    init(jsonNumber: JSONNumber, policy: JSONNumberConversionPolicy = .exact, limits: JSONLimits = .balanced) throws {
        self = try jsonNumber.doubleValue(policy: policy, limits: limits)
    }
}

public extension Decimal {
    /// Projects an exact JSON decimal into Foundation's finite-precision Decimal.
    ///
    /// Delegates once to ``JSONNumber/decimalValue(policy:limits:)``. Exact policy
    /// verifies mathematical equality; rounded policy still enforces target range
    /// and precision admission.
    /// - Parameters:
    ///   - jsonNumber: The exact decimal value to project.
    ///   - policy: Require equality or allow the delegate's finite rounding policy.
    ///   - limits: Finite conversion limits forwarded unchanged.
    /// - Throws: Precision/range failure, resource or configuration failure, or cancellation.
    init(jsonNumber: JSONNumber, policy: JSONNumberConversionPolicy = .exact, limits: JSONLimits = .balanced) throws {
        self = try jsonNumber.decimalValue(policy: policy, limits: limits)
    }
}
