// SPDX-License-Identifier: Apache-2.0
import JSON
/// Finite schema budgets, format policy and bounded diagnostic choices.
///
/// Format is annotation by default. Explicit assertion or a required assertion
/// vocabulary enables recognizers. Content annotations do not decode instance data.
public struct JSONSchemaOptions: Sendable {
    /// Finite capacities and work quotas applied to library-owned operations.
    public var limits: JSONLimits
    /// Whether optional known formats are asserted in addition to required vocabulary behavior.
    public var formatAssertion: Bool
    /// The flag or basic diagnostic format collected during evaluation.
    public var output: JSONValidationOutput
    /// Complete diagnostics throw on exhaustion; best-effort collection records incompleteness.
    public var diagnosticPolicy: JSONValidationDiagnosticPolicy
    /// Whether to retain output annotations from successful evaluation branches.
    public var collectAnnotations: Bool
    /// Opt-in behavior from earlier drafts. Empty by default: only Draft 2020-12 is processed.
    public var compatibility: JSONSchemaCompatibility = []
    /// Creates the value configuration; finite limits are checked at operation entry.
    ///
    /// - Parameters:
    ///   - limits: Finite inclusive capacities and work quotas for this call.
    ///   - formatAssertion: Enable optional known native format assertions.
    ///   - output: The diagnostics to collect.
    ///   - diagnosticPolicy: Complete or explicit best-effort diagnostics.
    ///   - collectAnnotations: Retain output annotations from successful branches.
    public init(limits: JSONLimits = .balanced, formatAssertion: Bool = false, output: JSONValidationOutput = .basic, diagnosticPolicy: JSONValidationDiagnosticPolicy = .complete, collectAnnotations: Bool = false) {
        self.limits = limits; self.formatAssertion = formatAssertion; self.output = output
        self.diagnosticPolicy = diagnosticPolicy; self.collectAnnotations = collectAnnotations
    }
}

/// Opt-in behavior from drafts before 2020-12.
///
/// Every member is off by default, so the library processes only Draft 2020-12 unless a caller asks
/// for more. No member relaxes a Draft 2020-12 rule, enables online resolution or changes a budget.
public struct JSONSchemaCompatibility: OptionSet, Sendable, Hashable {
    /// The bit set of enabled behaviors.
    public let rawValue: UInt8
    /// Creates a set from its bits.
    ///
    /// - Parameter rawValue: The bits of the enabled behaviors.
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    /// Evaluate the Draft 7 `dependencies` keyword in Draft 2020-12 and 2019-09 resources.
    ///
    /// An array entry asserts like `dependentRequired` and a schema entry applies like `dependentSchemas`.
    /// Without this member `dependencies` stays a non-applicative container, as Draft 2020-12 specifies.
    public static let legacyDependencies = Self(rawValue: 1 << 0)
    /// Process a resource whose `$schema` names Draft 7 or Draft 2019-09 under that draft's keywords.
    ///
    /// A keyword that the named draft does not define is ignored there. Draft 7 ignores the
    /// siblings of `$ref`. A keyword whose meaning in that draft this library does not implement
    /// (an array-form `items`, `$recursiveRef`, `$recursiveAnchor`) fails compilation with
    /// ``JSONSchemaCompilationFailure/Category/dialect``. The resource must also satisfy the Draft 2020-12
    /// meta-schema. Without this member such a `$schema` fails compilation as an unknown dialect.
    public static let historicDialects = Self(rawValue: 1 << 1)
}
