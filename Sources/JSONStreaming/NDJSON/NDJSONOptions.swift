// SPDX-License-Identifier: Apache-2.0
import JSON
/// Finite per-record and iterator-lifetime limits for strict NDJSON.
public struct NDJSONOptions: Sendable {
    /// Finite capacities and work quotas applied to library-owned operations.
    public var limits: JSONLimits
    /// Requirements on every record beyond the grammar, such as `JSONInteroperability.iJSON`;
    /// none by default.
    public var interoperability: JSONInteroperability = .unrestricted
    /// Creates the value configuration; finite limits are checked at operation entry.
    ///
    /// - Parameters:
    ///   - limits: Finite inclusive capacities and work quotas for this call.
    public init(limits: JSONLimits = .balanced) { self.limits = limits }
    /// Creates the value configuration with requirements for interoperable records.
    ///
    /// - Parameters:
    ///   - limits: Finite inclusive capacities and work quotas for this call.
    ///   - interoperability: Requirements beyond the grammar, such as `JSONInteroperability.iJSON`.
    public init(limits: JSONLimits = .balanced, interoperability: JSONInteroperability) {
        self.limits = limits; self.interoperability = interoperability
    }
}
