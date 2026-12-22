// SPDX-License-Identifier: Apache-2.0
import JSON
/// A schema admission, dialect, reference or meta-schema error.
///
/// This is an operational failure, not an instance-invalid verdict.
public struct JSONSchemaCompilationFailure: Error, Sendable, Equatable {
    /// The schema-compilation condition that failed.
    ///
    /// The cases are frozen for all 2.x releases: an exhaustive `switch` keeps
    /// compiling, and new failures are reported under an existing category.
    public enum Category: String, Sendable {
        /// The schema root is neither an object nor a Boolean.
        case rootKind
        /// The declared dialect is unsupported or inconsistent.
        case dialect
        /// A required vocabulary or assertion behavior is unsupported.
        case vocabulary
        /// A schema keyword declaration is malformed.
        case schemaSyntax
        /// A resource identifier is malformed, missing or ambiguous.
        case identifier
        /// An anchor is malformed or ambiguous.
        case anchor
        /// A referenced offline resource was not supplied.
        case missingResource
        /// A reference cannot resolve to a schema target.
        case reference
        /// The schema does not satisfy its supplied or packaged meta-schema.
        case metaSchema
    }
    /// The stable error category.
    public let category: Category
    /// The document Pointer of the failed schema declaration, when available.
    public let location: JSONPointer?
    /// Creates a bounded compilation failure with an optional declaration Pointer.
    ///
    /// - Parameters:
    ///   - category: The stable failure category.
    ///   - location: Optional source/declaration location.
    public init(_ category: Category, location: JSONPointer? = nil) { self.category = category; self.location = location }

    /// Projects this error into fixed family/code metadata under a separate finite budget.
    /// The original error remains the authority for specialized associated values.
    /// - Parameters:
    ///   - includeLocation: Opt in to available location metadata; no source is inferred.
    ///   - limits: Finite budget for this projection.
    /// - Throws: Projection resource or configuration failure, or task cancellation.
    public func structuredDiagnostic(includeLocation: Bool = false, limits: JSONLimits = .balanced) throws -> JSONStructuredDiagnostic {
        try JSONStructuredDiagnostic.make(family: "JSONSchemaCompilationFailure", category: "compilation", code: category.rawValue, pointer: location, includeLocation: includeLocation, limits: limits)
    }
}
