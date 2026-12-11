// SPDX-License-Identifier: Apache-2.0
/// A bounded, deliberately non-exhaustive projection of a library error.
/// Keep the original error for handling, including its specialized associated data.
/// The family qualifies the code; categories are product-local, not a severity scale.
/// No rejected payload, caller error description or reflected value is retained.
/// Location metadata is opt-in. Projection itself is a separate finite operation,
/// not a refund or replacement of the failed operation's resource ledger.
public struct JSONStructuredDiagnostic: Sendable {
    /// Stable family identifier, independent of reflection or localization.
    public let family: String
    /// Stable product-local category, or `operation` for ungrouped cases.
    public let category: String
    /// Stable reason identifier within the family.
    public let code: String
    /// Optional attempted typed path; nil means omitted or unavailable, not root.
    public let typedLocation: [JSONLocationComponent]?
    /// Optional core source position, retained only when explicitly requested.
    public let sourceLocation: JSONSourceLocation?
    /// Optional coherent original span when the owning error carries one.
    public let sourceSpan: JSONSourceSpan?
    /// Optional schema declaration Pointer, not a typed instance location.
    public let declarationPointer: JSONPointer?
    /// Optional product-relative byte offset, never converted into a source span.
    public let byteOffset: UInt64?
    /// Stable resource metric when the originating error identifies one.
    public let resourceMetric: String?
    /// Resource subsystem when explicitly supplied by the owning error.
    public let resourceDomain: String?
    /// Inclusive resource ceiling, if supplied and representable.
    public let resourceLimit: UInt64?
    /// Attempted resource usage, if supplied and representable.
    public let resourceAttemptedUsage: UInt64?
    /// Whether the originating failure explicitly reports counter overflow.
    public let resourceOverflow: Bool

    /// Classifies core, access, envelope and cancellation errors; other errors
    /// produce a caller-error classification without invoking their descriptions.
    /// Use the owning product's typed adapter for its specialized errors.
    /// - Parameters:
    ///   - error: The original error, which is not consumed or changed.
    ///   - includeLocation: Opt in to available typed paths, positions and spans.
    ///   - limits: Finite budget for this independent projection.
    /// - Throws: Projection resource or configuration failure, or task cancellation.
    public static func classify(_ error: any Error, includeLocation: Bool = false,
                                limits: JSONLimits = .balanced) throws -> JSONStructuredDiagnostic {
        if let access = error as? JSONAccessFailure {
            return try make(family: "JSONAccessFailure", category: access.cause.category.rawValue,
                            code: access.cause.code.rawValue, path: access.path,
                            source: access.cause.location, nativeResource: access.cause.resource,
                            includeLocation: includeLocation, limits: limits)
        }
        if let failure = error as? JSONFailure {
            return try make(family: "JSONFailure", category: failure.category.rawValue,
                            code: failure.code.rawValue, source: failure.location,
                            nativeResource: failure.resource, includeLocation: includeLocation, limits: limits)
        }
        if let envelope = error as? JSONEnvelopeFailure {
            return try envelope.structuredDiagnostic(includeLocation: includeLocation, limits: limits)
        }
        if error is CancellationError {
            return try make(family: "CancellationError", category: "cancellation", code: "cancelled",
                            includeLocation: includeLocation, limits: limits)
        }
        return try make(family: "callerError", category: "caller", code: "unclassified",
                        includeLocation: includeLocation, limits: limits)
    }

    // Only package-owned adapters can construct a projection. The Strings passed
    // here must be fixed family/reason identifiers, not reflected error payloads.
    // Fixed scalar result slots use the existing logical node weight; variable
    // text and path storage are admitted before publication. No partial result.
    package static func make(family: String, category: String, code: String,
                             path: [JSONLocationComponent]? = nil, source: JSONSourceLocation? = nil,
                             span: JSONSourceSpan? = nil, pointer: JSONPointer? = nil, offset: UInt64? = nil,
                             nativeResource: JSONResourceViolation? = nil,
                             metric: String? = nil, domain: String? = nil,
                             limit: UInt64? = nil, attempted: UInt64? = nil, overflow: Bool = false,
                             includeLocation: Bool, limits: JSONLimits) throws -> Self {
        var meter = try JSONWorkMeter(limits: limits, domain: .core)
        let metric = nativeResource?.metric.rawValue ?? metric
        let domain = nativeResource?.domain.rawValue ?? domain
        try meter.retain(JSONLogicalWeights.node)
        var diagnosticBytes: UInt64 = 0
        for text in [family, category, code, metric, domain] {
            guard let text else { continue }
            try JSONAdmission.text(text, meter: &meter, owned: true)
            for _ in text.utf8 {
                try meter.work()
                diagnosticBytes = try meter.adding(.diagnosticBytes, diagnosticBytes, 1)
            }
        }
        var admittedPath: [JSONLocationComponent]?
        var admittedPointer: JSONPointer?
        if includeLocation {
            if let path {
                var result: [JSONLocationComponent] = [], admission = JSONTypedLocationAdmission(diagnosticPrefixBytes: diagnosticBytes)
                for part in path {
                    _ = try admission.admit(part, diagnostic: true, meter: &meter)
                    result.append(part)
                }
                diagnosticBytes = try meter.adding(.diagnosticBytes, diagnosticBytes, admission.byteCount)
                admittedPath = result
            }
            if let pointer {
                // Re-admit even caller-constructed declaration Pointers. Do not
                // guess container kind from numeric tokens or invent a source span.
                var admission = JSONTypedLocationAdmission(diagnosticPrefixBytes: diagnosticBytes)
                for token in pointer.tokens { _ = try admission.admit(.key(token), diagnostic: true, meter: &meter) }
                admittedPointer = pointer
            }
        }
        try meter.checkpoint()
        return Self(family: family, category: category, code: code, typedLocation: admittedPath,
                    sourceLocation: includeLocation ? source : nil, sourceSpan: includeLocation ? span : nil,
                    declarationPointer: admittedPointer, byteOffset: includeLocation ? offset : nil,
                    resourceMetric: metric, resourceDomain: domain,
                    resourceLimit: nativeResource?.limit ?? limit,
                    resourceAttemptedUsage: nativeResource != nil ? nativeResource?.attemptedUsage : attempted,
                    resourceOverflow: nativeResource?.overflow ?? overflow)
    }
}
