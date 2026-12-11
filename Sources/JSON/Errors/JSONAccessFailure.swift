// SPDX-License-Identifier: Apache-2.0
/// An ordinary read failure with a complete bounded typed path and no JSON payload.
///
/// Resource failures, limit configuration errors and cancellation keep their own
/// types. A mapped read can attach the selected value or missing member's parent
/// location to the cause. Replaced/unmapped documents never invent a location.
public struct JSONAccessFailure: Error, Sendable {
    /// The stable navigation, kind or conversion failure, with an optional source location.
    public let cause: JSONFailure
    /// The exact attempted key/index path, including the failing hop.
    public let path: [JSONLocationComponent]
    package init(cause: JSONFailure, path: [JSONLocationComponent]) { self.cause = cause; self.path = path }

    /// Projects this error into fixed family/code metadata under a separate finite budget.
    /// The original error remains the authority for specialized associated values.
    /// - Parameters:
    ///   - includeLocation: Opt in to available location metadata; no source is inferred.
    ///   - limits: Finite budget for this projection.
    /// - Throws: Projection resource or configuration failure, or task cancellation.
    public func structuredDiagnostic(includeLocation: Bool = false, limits: JSONLimits = .balanced) throws -> JSONStructuredDiagnostic {
        try JSONStructuredDiagnostic.classify(self, includeLocation: includeLocation, limits: limits)
    }
}
