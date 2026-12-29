// SPDX-License-Identifier: Apache-2.0
import JSON

/// The number that says how a tagged data item is to be read.
///
/// Every number is allowed, and an unknown tag stays in the value. The constants name the
/// tags of RFC 8949, section 3.4.
public struct CBORTag: RawRepresentable, Sendable, Hashable, ExpressibleByIntegerLiteral, CustomStringConvertible {
    /// The tag number.
    public let rawValue: UInt64
    /// Creates a tag from its number.
    ///
    /// - Parameter rawValue: The tag number.
    public init(rawValue: UInt64) { self.rawValue = rawValue }
    /// Creates a tag from a literal number.
    ///
    /// - Parameter value: The tag number.
    public init(integerLiteral value: UInt64) { rawValue = value }
    /// The tag number in decimal digits.
    public var description: String { String(rawValue) }
    /// Date and time as RFC 3339 text (0).
    public static let dateTimeText: CBORTag = 0
    /// Seconds since 1970-01-01T00:00Z (1).
    public static let epochTime: CBORTag = 1
    /// A non-negative integer of any size as bytes (2).
    public static let positiveBignum: CBORTag = 2
    /// A negative integer of any size as bytes (3).
    public static let negativeBignum: CBORTag = 3
    /// An array of exponent and mantissa, to base ten (4).
    public static let decimalFraction: CBORTag = 4
    /// An array of exponent and mantissa, to base two (5).
    public static let bigfloat: CBORTag = 5
    /// Bytes that become base64url text in JSON (21).
    public static let expectedBase64URL: CBORTag = 21
    /// Bytes that become base64 text in JSON (22).
    public static let expectedBase64: CBORTag = 22
    /// Bytes that become hexadecimal text in JSON (23).
    public static let expectedBase16: CBORTag = 23
    /// Bytes that hold one encoded data item (24).
    public static let encodedCBOR: CBORTag = 24
    /// A URI as text (32).
    public static let uri: CBORTag = 32
    /// A marker that the data is CBOR, without further meaning (55799).
    public static let selfDescribedCBOR: CBORTag = 55799
}
