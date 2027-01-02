// SPDX-License-Identifier: Apache-2.0
import JSON

/// How CBOR values without a JSON form are treated when converting to JSON.
///
/// Every substitute loses something, so ``strict`` refuses such values and names where
/// they are. ``substituting`` follows the advice of RFC 8949, section 6.1; the single
/// properties choose substitutes one by one.
public struct CBORToJSONOptions: Sendable {
    /// What happens to byte strings.
    public enum BytesPolicy: Sendable, Hashable {
        /// Byte strings are an error.
        case refuse
        /// Bytes become text: base64url without padding, or the form that an enclosing
        /// tag 21, 22 or 23 asks for (base64url, base64 or uppercase hexadecimal).
        case text
    }
    /// What happens to map keys that are not text.
    public enum KeyPolicy: Sendable, Hashable {
        /// Only text keys are accepted.
        case textOnly
        /// Integer keys become decimal digits; keys that collide then are still an error.
        case integersAsText
    }
    /// What happens to tags without a JSON meaning, such as dates.
    ///
    /// Tags for exact numbers (2 through 5) always become numbers, and the marker for
    /// self-described CBOR (55799) is always dropped.
    public enum TagPolicy: Sendable, Hashable {
        /// Other tags are an error.
        case refuse
        /// The content is used and the tag is dropped.
        case dropTag
    }
    /// What happens to `undefined`, unassigned simple values, NaN and infinities.
    public enum MissingValuePolicy: Sendable, Hashable {
        /// These values are an error.
        case refuse
        /// These values become `null`.
        case null
    }
    /// Finite capacities and work quotas for the conversion.
    public var limits: JSONLimits
    /// What happens to byte strings.
    public var bytes: BytesPolicy
    /// What happens to map keys that are not text.
    public var keys: KeyPolicy
    /// What happens to tags without a JSON meaning.
    public var tags: TagPolicy
    /// What happens to values JSON has no counterpart for.
    public var missingValues: MissingValuePolicy
    /// Creates the options; the defaults refuse everything JSON cannot hold.
    ///
    /// - Parameters:
    ///   - limits: Finite inclusive capacities and work quotas for the call.
    ///   - bytes: What happens to byte strings.
    ///   - keys: What happens to map keys that are not text.
    ///   - tags: What happens to tags without a JSON meaning.
    ///   - missingValues: What happens to values JSON has no counterpart for.
    public init(limits: JSONLimits = .balanced, bytes: BytesPolicy = .refuse, keys: KeyPolicy = .textOnly,
                tags: TagPolicy = .refuse, missingValues: MissingValuePolicy = .refuse) {
        self.limits = limits; self.bytes = bytes; self.keys = keys; self.tags = tags; self.missingValues = missingValues
    }
    /// Refuses everything JSON cannot hold.
    public static let strict = Self()
    /// Uses every substitute.
    public static let substituting = Self(bytes: .text, keys: .integersAsText, tags: .dropTag, missingValues: .null)
}

/// How JSON numbers become CBOR.
public struct CBORFromJSONOptions: Sendable {
    /// Which CBOR forms a number may take.
    ///
    /// Integers from -2^64 through 2^64 - 1 are always CBOR integers. Other numbers
    /// become floating-point values when JSON gets the same digits back from them, as it
    /// does for `0.1`. The policies differ for the numbers that are left.
    public enum NumberPolicy: Sendable, Hashable {
        /// Such numbers stay exact as big integers (tags 2 and 3) or decimal fractions (tag 4).
        /// Integers with at most 64 trailing zeros prefer the big integer to a floating-point value.
        case exact
        /// Such numbers are an error, so the output has no number tags.
        case refusing
        /// Such numbers are rounded to the nearest `Double`; beyond its range they are an error.
        case rounded
    }
    /// Finite capacities and work quotas for the conversion.
    public var limits: JSONLimits
    /// Which CBOR forms a number may take.
    public var numbers: NumberPolicy
    /// Creates the options.
    ///
    /// - Parameters:
    ///   - limits: Finite inclusive capacities and work quotas for the call.
    ///   - numbers: Which CBOR forms a number may take.
    public init(limits: JSONLimits = .balanced, numbers: NumberPolicy = .exact) { self.limits = limits; self.numbers = numbers }
}
