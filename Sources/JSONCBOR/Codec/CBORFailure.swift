// SPDX-License-Identifier: Apache-2.0
import JSON

extension JSONFailure.Code {
    /// The input is valid CBOR but not in the deterministic encoding that was required.
    public static let nondeterministicCBOR = Self(rawValue: "nondeterministicCBOR")
    /// JSON has no form for a CBOR byte string.
    public static let unrepresentableBytes = Self(rawValue: "unrepresentableBytes")
    /// JSON has no form for the meaning of a CBOR tag.
    public static let unrepresentableTag = Self(rawValue: "unrepresentableTag")
    /// JSON has no form for `undefined` or an unassigned simple value.
    public static let unrepresentableSimpleValue = Self(rawValue: "unrepresentableSimpleValue")
    /// JSON has no form for NaN and the infinities.
    public static let unrepresentableFloat = Self(rawValue: "unrepresentableFloat")
    /// JSON objects have text keys only.
    public static let unrepresentableKey = Self(rawValue: "unrepresentableKey")
}
extension JSONOperationDomain {
    /// Reading, writing or converting CBOR.
    public static let cbor = Self(rawValue: "cbor")
}
