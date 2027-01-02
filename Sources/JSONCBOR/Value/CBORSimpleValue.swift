// SPDX-License-Identifier: Apache-2.0
import JSON

/// A value without content, such as `null`, identified by a number.
///
/// Numbers 0 through 19 and 32 through 255 are unassigned and stay in the value when
/// read. The numbers 24 through 31 cannot occur in CBOR.
public struct CBORSimpleValue: RawRepresentable, Sendable, Hashable {
    /// The number of the simple value.
    public let rawValue: UInt8
    /// Creates a simple value from its number; nil for 24 through 31.
    ///
    /// - Parameter rawValue: The number.
    public init?(rawValue: UInt8) {
        guard !(24...31).contains(rawValue) else { return nil }
        self.rawValue = rawValue
    }
    private init(_ rawValue: UInt8) { self.rawValue = rawValue }
    /// The Boolean value `false` (20).
    public static let `false` = Self(20)
    /// The Boolean value `true` (21).
    public static let `true` = Self(21)
    /// The value `null` (22).
    public static let null = Self(22)
    /// The value `undefined` (23).
    public static let undefined = Self(23)
}
