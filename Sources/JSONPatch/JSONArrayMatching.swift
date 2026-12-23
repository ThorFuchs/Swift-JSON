// SPDX-License-Identifier: Apache-2.0
import JSON
/// How `JSONPatch.difference` decides which elements of two arrays correspond.
public struct JSONArrayMatching: Sendable, Hashable {
    package let key: JSONKey?
    /// Keeps the longest equal prefix and suffix and compares the rest by position.
    public static let position = JSONArrayMatching(key: nil)
    /// Matches records by an identifying member, such as `id`, in every array.
    ///
    /// The key applies to an array when, in both documents, every element is an object
    /// whose member `name` is a string or a number and no two elements share its value.
    /// Strings compare by exact scalars and numbers by decimal value, so `1` and `1.0`
    /// are the same identifier but `1` and `"1"` are not. Any other array is matched
    /// by ``position``.
    ///
    /// - Parameter name: The exact member name that identifies a record.
    public static func key(_ name: String) -> JSONArrayMatching { JSONArrayMatching(key: JSONKey(name)) }
}
