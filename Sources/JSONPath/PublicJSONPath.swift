// SPDX-License-Identifier: Apache-2.0
import JSON

/// A structured query compilation refusal with a zero-based UTF-8 byte position.
/// Resource and configuration failures, and cancellation, are `JSONFailure`. A nesting refusal is a policy boundary, not invalid RFC syntax.
public struct JSONPathCompilationFailure: Error, Sendable, Equatable {
    /// The stable reason for rejecting a query before evaluation.
    public enum Reason: String, Sendable {
        /// The query violates the grammar or static function/operand typing.
        case invalidSyntax
        /// A selector integer exceeds the interoperable RFC 9535 range.
        case integerOutOfRange
        /// The implementation's finite combined grammar nesting ceiling was reached.
        case nestingLimit
    }
    /// The reason for the compilation refusal.
    public let reason: Reason
    /// Zero-based UTF-8 position of the parser at refusal, or start of a rejected numeric literal.
    public let byteOffset: UInt64

    /// Projects this error into fixed family/code metadata under a separate finite budget.
    /// The original error remains the authority for specialized associated values.
    /// - Parameters:
    ///   - includeLocation: Opt in to available location metadata; no source is inferred.
    ///   - limits: Finite budget for this projection.
    /// - Throws: Projection resource or configuration failure, or task cancellation.
    public func structuredDiagnostic(includeLocation: Bool = false, limits: JSONLimits = .balanced) throws(JSONFailure) -> JSONStructuredDiagnostic {
        try JSONFailure.typed {
            try JSONStructuredDiagnostic.make(family: "JSONPathCompilationFailure", category: "compilation", code: reason.rawValue, offset: byteOffset, includeLocation: includeLocation, limits: limits)
        }
    }
}

/// An opaque immutable compiled RFC 9535 query, shareable across tasks.
/// Obtain a plan through `JSONPathCompiler`; each evaluation re-admits it under
/// its own finite limits. No AST, mutable state, or executable closure is exposed.
public struct CompiledJSONPath: Sendable {
    fileprivate let plan: JSONPathPlan

    /// Evaluates this plan once, re-admitting the root and plan under finite limits.
    /// - Parameters:
    ///   - root: The immutable exact JSON root.
    ///   - limits: Finite policy for this independent evaluation.
    /// - Returns: Complete ordered occurrences, including repeats.
    /// - Throws: Resource or configuration failure, or cancellation; no partial successful result.
    public func evaluate(_ root: JSON, limits: JSONLimits = .balanced) throws(JSONFailure) -> [JSONPathMatch] {
        try JSONFailure.typed {
            try JSONPathEvaluator(limits: limits).evaluate(root, using: self)
        }
    }
    /// Evaluates this plan and returns the successful evaluation's accounting.
    /// - Parameters:
    ///   - root: The immutable exact JSON root.
    ///   - limits: Finite policy for this independent evaluation.
    ///   - statistics: Receives the charged counts when the operation succeeds; unchanged on failure.
    /// - Returns: Complete ordered occurrences and statistics; output bytes count normalized paths.
    /// - Throws: Resource or configuration failure, or cancellation; no report on failure.
    public func evaluate(_ root: JSON, limits: JSONLimits = .balanced, statistics: inout JSONOperationStatistics) throws(JSONFailure) -> [JSONPathMatch] {
        try JSONFailure.typed {
            let report = try evaluateReport(root, limits: limits)
            statistics = report.statistics
            return report.result
        }
    }
    /// Evaluates this plan and returns the successful evaluation's accounting.
    /// - Parameters:
    ///   - root: The immutable exact JSON root.
    ///   - limits: Finite policy for this independent evaluation.
    /// - Returns: Complete ordered occurrences and statistics; output bytes count normalized paths.
    /// - Throws: Resource or configuration failure, or cancellation; no report on failure.
    package func evaluateReport(_ root: JSON, limits: JSONLimits = .balanced) throws -> JSONOperationReport<[JSONPathMatch]> {
        try JSONPathEvaluator(limits: limits).evaluateReport(root, using: self)
    }
}

/// A synchronous, bounded JSONPath compiler with immutable configuration.
public struct JSONPathCompiler: Sendable {
    /// Finite capacities and cumulative work quotas for each compilation.
    public let limits: JSONLimits

    /// Creates a compiler; limits are validated at operation entry.
    /// - Parameters:
    ///   - limits: Finite policy for each independent compilation.
    public init(limits: JSONLimits = .balanced) { self.limits = limits }

    /// Compiles one complete RFC 9535 query into an opaque plan.
    /// - Returns: The immutable, reusable plan.
    /// - Throws: `JSONPathCompilationFailure`, `JSONFailure`, or cancellation.
    /// - Parameters:
    ///   - query: The complete query text, interpreted as exact UTF-8.
    public func compile(_ query: String) throws -> CompiledJSONPath {
        try compileReport(query).result
    }

    /// Compiles one query and reports its charged resource usage.
    /// - Returns: A plan and the successful compilation's statistics.
    /// - Throws: `JSONPathCompilationFailure`, `JSONFailure`, or cancellation; no report on failure.
    /// - Parameters:
    ///   - query: The complete query text, interpreted as exact UTF-8.
    ///   - statistics: Receives the charged counts when the operation succeeds; unchanged on failure.
    public func compile(_ query: String, statistics: inout JSONOperationStatistics) throws -> CompiledJSONPath {
        let report = try compileReport(query)
        statistics = report.statistics
        return report.result
    }
    /// Compiles one query and reports its charged resource usage.
    /// - Returns: A plan and the successful compilation's statistics.
    /// - Throws: `JSONPathCompilationFailure`, `JSONFailure`, or cancellation; no report on failure.
    /// - Parameters:
    ///   - query: The complete query text, interpreted as exact UTF-8.
    package func compileReport(_ query: String) throws -> JSONOperationReport<CompiledJSONPath> {
        let report = try Self.compile(query, limits: limits)
        return .init(result: CompiledJSONPath(plan: report.result), statistics: report.statistics)
    }
}

/// A synchronous, bounded JSONPath evaluator with immutable configuration.
/// Each call owns one ledger and admits the root and plan anew. Arrays are
/// traversed in order; object visitation chooses insertion order. Results retain
/// all occurrences, including duplicates. An empty list is a valid result.
public struct JSONPathEvaluator: Sendable {
    /// Finite capacities and cumulative work quotas for each evaluation.
    public let limits: JSONLimits

    /// Creates an evaluator; limits are validated at operation entry.
    /// - Parameters:
    ///   - limits: Finite policy for each independent evaluation.
    public init(limits: JSONLimits = .balanced) { self.limits = limits }

    /// Evaluates a plan against one exact JSON root.
    /// - Returns: Complete ordered occurrences, not a set of unique nodes.
    /// - Throws: `JSONFailure` or cancellation; no partial successful result.
    /// - Parameters:
    ///   - root: The immutable JSON value to admit and query.
    ///   - plan: A compiled query re-admitted to the evaluation policy.
    public func evaluate(_ root: JSON, using plan: CompiledJSONPath) throws(JSONFailure) -> [JSONPathMatch] {
        try JSONFailure.typed {
            try evaluateReport(root, using: plan).result
        }
    }

    /// Evaluates a plan and reports its charged resource usage.
    /// Output bytes count emitted normalized-path UTF-8, not serialized values.
    /// Logical retention does not measure native stack bytes, allocator use or RSS.
    /// - Returns: Complete ordered occurrences and successful evaluation statistics.
    /// - Throws: `JSONFailure` or cancellation; no report on failure.
    /// - Parameters:
    ///   - root: The immutable JSON value to admit and query.
    ///   - plan: A compiled query re-admitted to the evaluation policy.
    ///   - statistics: Receives the charged counts when the operation succeeds; unchanged on failure.
    public func evaluate(_ root: JSON, using plan: CompiledJSONPath, statistics: inout JSONOperationStatistics) throws(JSONFailure) -> [JSONPathMatch] {
        try JSONFailure.typed {
            let report = try evaluateReport(root, using: plan)
            statistics = report.statistics
            return report.result
        }
    }
    /// Evaluates a plan and reports its charged resource usage.
    /// Output bytes count emitted normalized-path UTF-8, not serialized values.
    /// Logical retention does not measure native stack bytes, allocator use or RSS.
    /// - Returns: Complete ordered occurrences and successful evaluation statistics.
    /// - Throws: `JSONFailure` or cancellation; no report on failure.
    /// - Parameters:
    ///   - root: The immutable JSON value to admit and query.
    ///   - plan: A compiled query re-admitted to the evaluation policy.
    package func evaluateReport(_ root: JSON, using plan: CompiledJSONPath) throws -> JSONOperationReport<[JSONPathMatch]> {
        try Self.evaluate(root, using: plan.plan, limits: limits)
    }
}
