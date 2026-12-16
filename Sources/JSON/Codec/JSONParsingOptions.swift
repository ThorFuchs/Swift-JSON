// SPDX-License-Identifier: Apache-2.0
/// Finite resource policy and input dialect for parsing.
public struct JSONParsingOptions: Sendable {
    /// Finite capacities and work quotas applied to library-owned operations.
    public var limits: JSONLimits
    /// The accepted input dialect; strict RFC 8259 unless JSONC is requested.
    public var syntax: JSONSyntax
    /// Creates the value configuration; finite limits are checked at operation entry.
    ///
    /// - Parameters:
    ///   - limits: Finite inclusive capacities and work quotas for this call.
    public init(limits: JSONLimits = .balanced) { self.limits = limits; self.syntax = .strict }
    /// Creates the value configuration with an explicit input dialect.
    ///
    /// ```swift
    /// let settings = try JSONParser(options: .init(syntax: .jsonc)).parse(text)
    /// ```
    ///
    /// - Parameters:
    ///   - limits: Finite inclusive capacities and work quotas for this call.
    ///   - syntax: The accepted input dialect, such as ``JSONSyntax/jsonc``.
    public init(limits: JSONLimits = .balanced, syntax: JSONSyntax) { self.limits = limits; self.syntax = syntax }
}
