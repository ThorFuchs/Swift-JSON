// SPDX-License-Identifier: Apache-2.0
import JSON

/// What an inferred schema states beyond kinds, members and required members.
///
/// Everything here is off by default. ``enumLimit``, ``exampleLimit`` and
/// ``includesBounds`` copy sample data into the schema; leave them off when the
/// samples are confidential and the schema is not.
public struct JSONSchemaInferenceOptions: Sendable {
    /// Close every object with `additionalProperties: false`.
    public var closesObjects = false
    /// The most different strings an `enum` may list; 0 writes none. An `enum` is
    /// written only where every value is a string or `null` and the strings repeat:
    /// on average, each one must have been seen at least twice. A detected format takes
    /// its place: repeated dates are still dates.
    public var enumLimit = 0
    /// Write `format` where every string is a `date-time`, `date`, `uuid`, `uri` or `email`.
    /// A `uri` must contain `://`, so that text such as `note:x` is not taken for one.
    public var detectsFormats = false
    /// Write the smallest and largest number seen as `minimum` and `maximum`.
    public var includesBounds = false
    /// The most different strings and numbers to list as `examples`; 0 writes none.
    public var exampleLimit = 0
    /// The longest array to describe by position, with `prefixItems`; 0 describes none.
    /// It applies where all arrays have the same length, such as coordinate pairs.
    public var tupleLimit = 0
    /// Finite limits for all samples and the schema together. Size limits such as
    /// `nodes` apply to each sample; work and retained bytes add up.
    public var limits: JSONLimits

    /// Creates options that describe kinds, members and required members only.
    /// - Parameter limits: Finite limits for all samples and the schema together.
    public init(limits: JSONLimits = .balanced) { self.limits = limits }
}

/// Derives a JSON Schema 2020-12 from sample values.
///
/// ```swift
/// let records = try JSONParser().parse(#"[{"id":1,"tag":"a"},{"id":2}]"#).arrayValue ?? []
/// let schema = try JSONSchemaInference.infer(from: records)
/// // {"$schema":"https://json-schema.org/draft/2020-12/schema","type":"object",
/// //  "properties":{"id":{"type":"integer"},"tag":{"type":"string"}},"required":["id"]}
/// ```
///
/// Every sample is valid against the result, also with format assertion. The schema
/// describes the samples, not the intent behind them: a member that happened to be
/// present in all of them is required, and data with other kinds will not validate.
/// Read it before you publish it.
///
/// - `type` lists the kinds seen, always in the same order, as a string or an array.
///   `integer` is used when every number was written without fraction and exponent;
///   `1.0` makes it `number`.
/// - `properties` keeps the order in which members first appeared. `required` lists the
///   members present in every object at that place; a `null` member is present.
/// - All elements of all arrays at one place share one `items` schema. It is absent when
///   the arrays were empty.
/// - Objects used as dictionaries, with a different key per entry, become one property
///   per key.
public enum JSONSchemaInference {
    /// Infers one schema that accepts every sample.
    ///
    /// Each element is one sample. For one document, pass an array with that document.
    /// Without samples the schema accepts everything.
    ///
    /// - Returns: An admitted schema document with a `$schema` member.
    /// - Throws: Configuration failure for a negative option, resource failure, or cancellation.
    ///
    /// - Parameters:
    ///   - samples: The values to describe, such as the records of a list.
    ///   - options: What to state beyond kinds and members, and the limits.
    public static func infer(from samples: some Sequence<JSON>, options: JSONSchemaInferenceOptions = .init()) throws(JSONFailure) -> JSONSchemaDocument {
        try JSONFailure.typed { try inferReport(from: samples, options: options).result }
    }
    /// Infers one schema with cumulative work accounting. See ``infer(from:options:)``.
    ///
    /// - Returns: An admitted schema document with a `$schema` member.
    /// - Throws: Configuration failure for a negative option, resource failure, or cancellation.
    ///
    /// - Parameters:
    ///   - samples: The values to describe, such as the records of a list.
    ///   - options: What to state beyond kinds and members, and the limits.
    ///   - statistics: Receives the charged counts when the operation succeeds; unchanged on failure.
    public static func infer(from samples: some Sequence<JSON>, options: JSONSchemaInferenceOptions = .init(), statistics: inout JSONOperationStatistics) throws(JSONFailure) -> JSONSchemaDocument {
        try JSONFailure.typed {
            let report = try inferReport(from: samples, options: options)
            statistics = report.statistics
            return report.result
        }
    }
    /// Infers one schema from samples that arrive over time, such as NDJSON records.
    ///
    /// Samples are not kept, so memory grows with the schema and not with the data.
    /// See ``infer(from:options:)`` for the rules.
    ///
    /// - Returns: An admitted schema document with a `$schema` member.
    /// - Throws: The sequence's own errors, configuration failure for a negative option,
    ///   resource failure, or cancellation.
    ///
    /// - Parameters:
    ///   - samples: The values to describe.
    ///   - options: What to state beyond kinds and members, and the limits.
    ///   - isolation: The actor the call runs on; the caller's by default.
    public static func infer<Samples: AsyncSequence>(from samples: Samples, options: JSONSchemaInferenceOptions = .init(),
                                                     isolation: isolated (any Actor)? = #isolation) async throws -> JSONSchemaDocument where Samples.Element == JSON {
        var meter = try JSONWorkMeter(limits: options.limits, domain: .core)
        var evidence = try JSONSchemaEvidence(options: options, meter: &meter)
        var iterator = samples.makeAsyncIterator()
        while let sample = try await iterator.next(isolation: isolation) {
            try evidence.admit(sample, meter: &meter)
        }
        return try evidence.document(meter: &meter)
    }
    package static func inferReport(from samples: some Sequence<JSON>, options: JSONSchemaInferenceOptions) throws -> JSONOperationReport<JSONSchemaDocument> {
        var meter = try JSONWorkMeter(limits: options.limits, domain: .core)
        var evidence = try JSONSchemaEvidence(options: options, meter: &meter)
        for sample in samples { try evidence.admit(sample, meter: &meter) }
        return .init(result: try evidence.document(meter: &meter), statistics: meter.statistics())
    }
}
