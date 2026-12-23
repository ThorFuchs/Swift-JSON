// SPDX-License-Identifier: Apache-2.0
import JSON
/// Finite iterator-lifetime limits and strict value framing.
public struct JSONStreamingOptions: Sendable {
    /// Finite capacities and work quotas applied to library-owned operations.
    public var limits: JSONLimits
    /// The strict boundary policy; the root-array reader always uses one array document.
    public var framing: JSONFraming
    /// The accepted input dialect. With comments allowed, a comment may also separate
    /// whitespace-separated values and may follow the last root.
    public var syntax: JSONSyntax
    /// Requirements on every value beyond the grammar, such as `JSONInteroperability.iJSON`;
    /// none by default.
    public var interoperability: JSONInteroperability = .unrestricted
    /// Creates the value configuration; finite limits are checked at operation entry.
    ///
    /// - Parameters:
    ///   - limits: Finite inclusive capacities and work quotas for this call.
    ///   - framing: Strict single-document or whitespace-separated value framing.
    public init(limits: JSONLimits = .balanced, framing: JSONFraming = .singleDocument) {
        self.limits = limits; self.framing = framing; self.syntax = .strict
    }
    /// Creates the value configuration with an explicit input dialect.
    ///
    /// - Parameters:
    ///   - limits: Finite inclusive capacities and work quotas for this call.
    ///   - framing: Strict single-document or whitespace-separated value framing.
    ///   - syntax: The accepted input dialect, such as `JSONSyntax.jsonc`.
    public init(limits: JSONLimits = .balanced, framing: JSONFraming = .singleDocument, syntax: JSONSyntax) {
        self.limits = limits; self.framing = framing; self.syntax = syntax
    }
    /// Creates the value configuration with requirements for interoperable input.
    ///
    /// - Parameters:
    ///   - limits: Finite inclusive capacities and work quotas for this call.
    ///   - framing: Strict single-document or whitespace-separated value framing.
    ///   - syntax: The accepted input dialect.
    ///   - interoperability: Requirements beyond the grammar, such as `JSONInteroperability.iJSON`.
    public init(limits: JSONLimits = .balanced, framing: JSONFraming = .singleDocument, syntax: JSONSyntax = .strict,
                interoperability: JSONInteroperability) {
        self.limits = limits; self.framing = framing; self.syntax = syntax; self.interoperability = interoperability
    }
}
