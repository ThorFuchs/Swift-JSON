// SPDX-License-Identifier: Apache-2.0
import JSON

/// An integer of CBOR's own range, -2^64 through 2^64 - 1.
///
/// Both ends lie outside `Int64`, and the lower one outside `UInt64` as well, so
/// ``value`` has 128 bits. Larger integers are byte strings with the tags
/// ``CBORTag/positiveBignum`` and ``CBORTag/negativeBignum``.
public struct CBORInteger: Sendable, Hashable, Comparable, ExpressibleByIntegerLiteral, CustomStringConvertible {
    /// Whether the integer is below zero.
    public let isNegative: Bool
    /// The number CBOR stores: the integer itself, or `-1 - value` for a negative one.
    package let argument: UInt64
    package init(isNegative: Bool, argument: UInt64) { self.isNegative = isNegative; self.argument = argument }
    /// Creates an integer from an `Int`.
    ///
    /// - Parameter value: The integer.
    public init(_ value: Int) { self.init(Int64(value)) }
    /// Creates an integer from an `Int64`.
    ///
    /// - Parameter value: The integer.
    public init(_ value: Int64) {
        isNegative = value < 0
        argument = UInt64(bitPattern: value < 0 ? ~value : value)
    }
    /// Creates an integer from a `UInt64`.
    ///
    /// - Parameter value: The integer.
    public init(_ value: UInt64) { isNegative = false; argument = value }
    /// Creates an integer when `value` lies in CBOR's range; otherwise nil.
    ///
    /// - Parameter value: Any integer.
    public init?<T: BinaryInteger>(exactly value: T) {
        if let small = Int64(exactly: value) { self.init(small); return }
        if let large = UInt64(exactly: value) { self.init(large); return }
        guard value < 0, let argument = UInt64(exactly: -1 - value) else { return nil }
        self.init(isNegative: true, argument: argument)
    }
    /// Creates an integer from a literal.
    ///
    /// - Parameter value: The literal.
    public init(integerLiteral value: Int64) { self.init(value) }
    /// The integer.
    public var value: Int128 { isNegative ? -1 - Int128(argument) : Int128(argument) }
    /// Orders integers by value.
    ///
    /// - Parameters:
    ///   - lhs: The left integer.
    ///   - rhs: The right integer.
    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.value < rhs.value }
    /// The decimal digits.
    public var description: String { value.description }
}

extension FixedWidthInteger {
    /// Converts a CBOR integer when it fits this type; otherwise nil.
    ///
    /// - Parameter integer: The CBOR integer.
    public init?(exactly integer: CBORInteger) { self.init(exactly: integer.value) }
}
