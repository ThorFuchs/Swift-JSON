// SPDX-License-Identifier: Apache-2.0
import JSON

/// An immutable validator with invocation-owned evaluation state.
///
/// A completed false verdict means ordinary invalidity. Resource exhaustion,
/// cancellation and evaluation errors throw through applicators and references.
public struct JSONSchemaValidator: Sendable {
    /// The immutable configuration used to create each invocation.
    public let options: JSONSchemaOptions
    /// Creates an immutable validator facade; each call owns independent evaluation state.
    ///
    /// - Parameters:
    ///   - options: The value configuration used by this facade or operation.
    public init(options: JSONSchemaOptions = .init()) { self.options = options }
    /// Evaluates one admitted instance against a shareable offline plan.
    ///
    /// - Returns: A completed valid or invalid verdict.
    /// - Throws: Evaluation errors, resource exhaustion or cancellation; these are not false verdicts.
    ///
    /// - Parameters:
    ///   - instance: The exact JSON instance to admit and evaluate.
    ///   - schema: The immutable compiled offline plan.
    public func validate(_ instance: JSON, against schema: CompiledJSONSchema) throws -> JSONValidationResult {
        try validateReport(instance, against: schema).result
    }
    /// Evaluates an admitted instance and reports successful cumulative evaluation work.
    ///
    /// - Returns: A valid or invalid verdict and charged counts.
    /// - Throws: Operational evaluation errors, resource exhaustion or cancellation; none is ordinary invalidity.
    ///
    /// - Parameters:
    ///   - instance: The exact JSON instance to admit and evaluate.
    ///   - schema: The immutable compiled offline plan.
    ///   - statistics: Receives the charged counts when the operation succeeds; unchanged on failure.
    public func validate(_ instance: JSON, against schema: CompiledJSONSchema, statistics: inout JSONOperationStatistics) throws -> JSONValidationResult {
        let report = try validateReport(instance, against: schema)
        statistics = report.statistics
        return report.result
    }
    /// Evaluates an admitted instance and reports successful cumulative evaluation work.
    ///
    /// - Returns: A valid or invalid verdict and charged counts.
    /// - Throws: Operational evaluation errors, resource exhaustion or cancellation; none is ordinary invalidity.
    ///
    /// - Parameters:
    ///   - instance: The exact JSON instance to admit and evaluate.
    ///   - schema: The immutable compiled offline plan.
    package func validateReport(_ instance: JSON, against schema: CompiledJSONSchema) throws -> JSONOperationReport<JSONValidationResult> {
        var meter = try JSONWorkMeter(limits: options.limits, domain: .schemaEvaluation)
        let result = try validate(instance, against: schema, meter: &meter)
        return .init(result: result, statistics: meter.statistics())
    }
    /// Evaluates an instance once, capturing condensed Detailed diagnostics.
    ///
    /// This explicitly selects Detailed capture regardless of the legacy
    /// options.output choice. All other validation options retain their meaning.
    /// - Returns: A completed verdict and immutable captured diagnostics.
    /// - Throws: Operational evaluation, resource or configuration failure, or cancellation.
    /// - Parameters:
    ///   - instance: The exact instance to admit and evaluate.
    ///   - schema: The immutable compiled offline plan.
    public func validateDetailed(_ instance: JSON, against schema: CompiledJSONSchema) throws -> JSONDetailedValidationResult {
        try validateDetailedReport(instance,against: schema).result
    }

    /// Captures Detailed diagnostics and reports the one evaluation's cumulative work.
    ///
    /// A complete policy refuses exhausted optional diagnostic capacity.
    /// Best effort may omit relevant evidence without changing the verdict;
    /// annotation and all other operational quotas remain binding.
    /// - Parameters:
    ///   - instance: The exact instance to admit and evaluate.
    ///   - schema: The immutable compiled offline plan.
    ///   - statistics: Receives the charged counts when the operation succeeds; unchanged on failure.
    /// - Throws: Operational evaluation, resource or configuration failure, or cancellation.
    public func validateDetailed(_ instance: JSON, against schema: CompiledJSONSchema, statistics: inout JSONOperationStatistics) throws -> JSONDetailedValidationResult {
        let report = try validateDetailedReport(instance, against: schema)
        statistics = report.statistics
        return report.result
    }
    /// Captures Detailed diagnostics and reports the one evaluation's cumulative work.
    ///
    /// A complete policy refuses exhausted optional diagnostic capacity.
    /// Best effort may omit relevant evidence without changing the verdict;
    /// annotation and all other operational quotas remain binding.
    /// - Parameters:
    ///   - instance: The exact instance to admit and evaluate.
    ///   - schema: The immutable compiled offline plan.
    /// - Throws: Operational evaluation, resource or configuration failure, or cancellation.
    package func validateDetailedReport(_ instance: JSON, against schema: CompiledJSONSchema) throws -> JSONOperationReport<JSONDetailedValidationResult> {
        let report = try validateDetailedCaptureWithReport(instance,against: schema)
        return .init(result: .init(fragment: report.result),statistics: report.statistics)
    }

    // D01.1 internal qualification entry; deliberately not the public facade.
    package func validateDetailedLeafWithReport(_ instance: JSON, against schema: CompiledJSONSchema) throws -> JSONOperationReport<JSONDetailedFragment> {
        try JSONFailure.checkCancellation()
        try options.limits.validate()
        var meter = try JSONWorkMeter(limits: options.limits, domain: .schemaEvaluation)
        try JSONAdmission.value(instance, meter: &meter)
        var evaluator = JSONSchemaEvaluation(plan: schema.plan, options: options)
        let result = try evaluator.evaluateDetailedLeaf(instance, at: schema.plan.root, meter: &meter)
        return .init(result: result, statistics: meter.statistics())
    }
    // D01.2A internal only; annotations intentionally refuse.
    package func validateDetailedApplicationsWithReport(_ instance: JSON, against schema: CompiledJSONSchema) throws -> JSONOperationReport<JSONDetailedFragment> {
        try JSONFailure.checkCancellation()
        try options.limits.validate()
        var meter = try JSONWorkMeter(limits: options.limits, domain: .schemaEvaluation)
        try JSONAdmission.value(instance, meter: &meter)
        var evaluator = JSONSchemaEvaluation(plan: schema.plan, options: options)
        let result = try evaluator.evaluateDetailedApplications(instance, at: schema.plan.root, meter: &meter)
        return .init(result: result, statistics: meter.statistics())
    }
    // D01.2B internal qualification entry. No public API admission yet.
    package func validateDetailedCaptureWithReport(_ instance: JSON, against schema: CompiledJSONSchema) throws -> JSONOperationReport<JSONDetailedFragment> {
        try JSONFailure.checkCancellation()
        try options.limits.validate()
        var meter = try JSONWorkMeter(limits: options.limits, domain: .schemaEvaluation)
        try JSONAdmission.value(instance, meter: &meter)
        var evaluator = JSONSchemaEvaluation(plan: schema.plan, options: options)
        let result = try evaluator.evaluateDetailedCapture(instance, at: schema.plan.root, meter: &meter)
        return .init(result: result, statistics: meter.statistics())
    }
    package func validate(_ instance: JSON, against schema: CompiledJSONSchema, meter: inout JSONWorkMeter) throws -> JSONValidationResult {
        try JSONAdmission.value(instance, meter: &meter)
        var evaluator = JSONSchemaEvaluation(plan: schema.plan, options: options)
        let result = try evaluator.evaluate(instance, at: schema.plan.root, meter: &meter)
        return result
    }
}
