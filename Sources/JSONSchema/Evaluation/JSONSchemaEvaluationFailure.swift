// SPDX-License-Identifier: Apache-2.0
import JSON
/// An operational evaluation or output error, separate from invalidity.
public struct JSONSchemaEvaluationFailure: Error, Sendable, Equatable {
    /// The operational condition that prevented a completed result.
    ///
    /// The cases are frozen for all 2.x releases: an exhaustive `switch` keeps
    /// compiling, and new failures are reported under an existing category.
    public enum Category: String, Sendable {
        /// An active reference repeats without advancing the instance location.
        case nonproductiveReference
        /// The evaluation backend cannot produce a valid operational result.
        case backend
        /// Requested output requires diagnostics that were not collected.
        case outputUnavailable
    }
    /// The stable error category.
    public let category: Category
    /// Creates a bounded operational evaluation failure.
    ///
    /// - Parameters:
    ///   - category: The stable failure category.
    public init(_ category: Category) { self.category = category }

    /// Projects this error into fixed family/code metadata under a separate finite budget.
    /// The original error remains the authority for specialized associated values.
    /// - Parameters:
    ///   - includeLocation: Opt in to available location metadata; no source is inferred.
    ///   - limits: Finite budget for this projection.
    /// - Throws: Projection resource or configuration failure, or task cancellation.
    public func structuredDiagnostic(includeLocation: Bool = false, limits: JSONLimits = .balanced) throws -> JSONStructuredDiagnostic {
        try JSONStructuredDiagnostic.make(family: "JSONSchemaEvaluationFailure", category: "evaluation", code: category.rawValue, includeLocation: includeLocation, limits: limits)
    }
}
