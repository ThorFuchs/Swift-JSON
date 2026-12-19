// SPDX-License-Identifier: Apache-2.0
import JSON

/// Offline provider schema checks and exact request fragments for structured output and tools.
///
/// The selected ``JSONSchemaProviderProfile`` names the provider, the API purpose and a
/// frozen rule revision. This facade never calls a service, selects a model, reads
/// credentials or rewrites declarations. A compatible local profile is not a remote
/// acceptance guarantee. Each compound operation owns one finite cumulative ledger
/// through compilation, checking, metadata, envelope construction and optional
/// native UTF-8 writing.
public struct JSONProviderSchema: Sendable {
    /// Frozen provider, API purpose, revision and qualified capability category.
    public let profile: JSONSchemaProviderProfile
    /// Finite native and provider-specific local capacities.
    public let limits: JSONSchemaProviderLimits
    /// Creates an immutable facade; configuration and profile support are checked at operation entry.
    /// - Parameters:
    ///   - profile: The provider profile, for example ``JSONSchemaProviderProfile/openAIResponsesFormatV1``.
    ///   - limits: Finite capacities for the complete owned operation.
    public init(profile: JSONSchemaProviderProfile, limits: JSONSchemaProviderLimits = .balanced) {
        self.profile = profile; self.limits = limits
    }
    /// Completes native compilation and local compatibility inspection without modifying the schema.
    /// - Parameters:
    ///   - schema: An admitted declaration; admission alone is not compilation.
    ///   - registry: Explicit offline resources. External-reference export remains incompatible.
    /// - Returns: Compatibility false for unsupported/unverified declarations.
    /// - Throws: Malformed schema, unresolved reference, unsupported profile, resource/configuration failure or cancellation.
    public func check(_ schema: JSONSchemaDocument, registry: JSONSchemaRegistry = .empty) throws -> JSONSchemaProviderCompatibility {
        try checkReport(schema, registry: registry).result
    }
    /// Checks compatibility with cumulative compilation/inspection accounting.
    /// - Parameters:
    ///   - schema: The exact admitted declaration to inspect.
    ///   - registry: Immutable explicitly supplied offline resources.
    ///   - statistics: Receives the charged counts when the operation succeeds; unchanged on failure.
    /// - Returns: Completed compatibility, including explicit issue truncation and charged work.
    /// - Throws: Native compilation, finite resource, configuration or cancellation failures.
    public func check(_ schema: JSONSchemaDocument, registry: JSONSchemaRegistry = .empty, statistics: inout JSONOperationStatistics) throws -> JSONSchemaProviderCompatibility {
        let report = try checkReport(schema, registry: registry)
        statistics = report.statistics
        return report.result
    }
    package func checkReport(_ schema: JSONSchemaDocument, registry: JSONSchemaRegistry = .empty) throws -> JSONOperationReport<JSONSchemaProviderCompatibility> {
        try validate()
        var meter = try JSONWorkMeter(limits: limits.json, domain: .schemaCompilation)
        let result = try check(schema.raw, retrievalURI: schema.retrievalURI, registry: registry, meter: &meter)
        return .init(result: result, statistics: meter.statistics())
    }
    /// Returns the request fragment the profile describes.
    ///
    /// For ``JSONSchemaProviderProfile/openAIResponsesFormatV1`` this is the object inserted
    /// at Responses `text.format`; for ``JSONSchemaProviderProfile/openAIResponsesFunctionV1``
    /// it is one flat Responses function tool.
    /// - Parameters:
    ///   - schema: Original exact schema; incompatible declarations are never lowered.
    ///   - name: Nonempty ASCII letters/digits/underscore/dash, at most 64 bytes.
    ///   - description: Optional exact description under finite metadata limits.
    ///   - registry: Explicit offline resources; no external bundling is performed.
    /// - Returns: Native JSON with the original schema and strict true.
    /// - Throws: Profile/metadata errors, incompatible report, native error, resource failure or cancellation.
    public func fragment(_ schema: JSONSchemaDocument, name: String, description: String? = nil, registry: JSONSchemaRegistry = .empty) throws -> JSON {
        try fragmentReport(schema, name: name, description: description, registry: registry).result
    }
    /// Returns the request fragment with complete owned accounting.
    /// - Parameters:
    ///   - schema: Exact admitted source schema.
    ///   - name: Frozen endpoint-compatible name.
    ///   - description: Optional bounded metadata.
    ///   - registry: Explicit immutable offline resources.
    ///   - statistics: Receives the charged counts when the operation succeeds; unchanged on failure.
    /// - Returns: The complete fragment.
    /// - Throws: Strict rejection or operational/configuration failure; no successful partial result.
    public func fragment(_ schema: JSONSchemaDocument, name: String, description: String? = nil, registry: JSONSchemaRegistry = .empty, statistics: inout JSONOperationStatistics) throws -> JSON {
        let report = try fragmentReport(schema, name: name, description: description, registry: registry)
        statistics = report.statistics
        return report.result
    }
    package func fragmentReport(_ schema: JSONSchemaDocument, name: String, description: String? = nil, registry: JSONSchemaRegistry = .empty) throws -> JSONOperationReport<JSON> {
        try validate()
        var meter = try JSONWorkMeter(limits: limits.json, domain: .schemaCompilation)
        let value = try prepare(schema.raw, name: name, description: description, registry: registry, retrievalURI: schema.retrievalURI, meter: &meter)
        return .init(result: value, statistics: meter.statistics())
    }
    /// Serializes the complete fragment with the native preserved-number writer.
    /// - Parameters:
    ///   - schema: Exact admitted source schema.
    ///   - name: Frozen endpoint-compatible name.
    ///   - description: Optional bounded metadata.
    ///   - registry: Explicit immutable offline resources.
    /// - Returns: UTF-8 bytes; this is not an HTTP request body wrapper.
    /// - Throws: Strict rejection or operational/configuration failure.
    public func fragmentBytes(_ schema: JSONSchemaDocument, name: String, description: String? = nil, registry: JSONSchemaRegistry = .empty) throws -> [UInt8] {
        try fragmentBytesReport(schema, name: name, description: description, registry: registry).result
    }
    /// Serializes the complete fragment with cumulative accounting, including the owned output copy.
    /// - Parameters:
    ///   - schema: Exact admitted source schema.
    ///   - name: Frozen endpoint-compatible name.
    ///   - description: Optional bounded metadata.
    ///   - registry: Explicit immutable offline resources.
    ///   - statistics: Receives the charged counts when the operation succeeds; unchanged on failure.
    /// - Returns: UTF-8 bytes; this is not an HTTP request body wrapper.
    /// - Throws: Strict rejection or operational/configuration failure.
    public func fragmentBytes(_ schema: JSONSchemaDocument, name: String, description: String? = nil, registry: JSONSchemaRegistry = .empty, statistics: inout JSONOperationStatistics) throws -> [UInt8] {
        let report = try fragmentBytesReport(schema, name: name, description: description, registry: registry)
        statistics = report.statistics
        return report.result
    }
    private func validate() throws {
        try limits.validate()
        guard profile.isSupported else { throw JSONSchemaProviderFailure.unsupportedProfile }
    }
    package func fragmentBytesReport(_ schema: JSONSchemaDocument, name: String, description: String? = nil, registry: JSONSchemaRegistry = .empty) throws -> JSONOperationReport<[UInt8]> {
        try validate()
        var meter = try JSONWorkMeter(limits: limits.json, domain: .schemaCompilation)
        let value = try prepare(schema.raw, name: name, description: description, registry: registry, retrievalURI: schema.retrievalURI, meter: &meter)
        let bytes = try JSONWriter(options: .init(limits: limits.json, numberStyle: .preserved)).write(value, meter: &meter)
        try meter.work(UInt64(bytes.count)); try meter.retain(UInt64(bytes.count))
        return .init(result: bytes, statistics: meter.statistics())
    }
    package func check(_ raw: JSON, retrievalURI: JSONSchemaURI? = nil, registry: JSONSchemaRegistry, meter: inout JSONWorkMeter) throws -> JSONSchemaProviderCompatibility {
        try validate(); try meter.checkpoint()
        let compiled = try JSONSchemaCompiler(options: .init(limits: meter.limits)).compile(raw, retrievalURI: retrievalURI, registry: registry, meter: &meter)
        var state = JSONSchemaProviderInspection(profile: profile, limits: limits)
        return try state.inspect(compiled, meter: &meter)
    }
    /// Borrowing composition used by the CLI; no public helper resets its ledger.
    package func prepare(_ raw: JSON, name: String, description: String?, registry: JSONSchemaRegistry,
                         retrievalURI: JSONSchemaURI? = nil, meter: inout JSONWorkMeter) throws -> JSON {
        try validate(); try meter.checkpoint()
        let isFormat = profile == .openAIResponsesFormatV1
        var state = JSONSchemaProviderInspection(profile: profile, limits: limits)
        try state.metadataText(name, meter: &meter)
        var size: UInt64 = 0
        for byte in name.utf8 {
            try meter.work(); size += 1
            guard (65...90).contains(byte) || (97...122).contains(byte) || (48...57).contains(byte) || byte == 95 || byte == 45 else { throw JSONSchemaProviderFailure.invalidMetadata }
        }
        guard size > 0 && size <= 64 else { throw JSONSchemaProviderFailure.invalidMetadata }
        try JSONAdmission.text(name, key: false, meter: &meter)
        if let description { try state.metadataText(description, meter: &meter); try JSONAdmission.text(description, key: false, meter: &meter) }
        let compiled = try JSONSchemaCompiler(options: .init(limits: meter.limits)).compile(raw, retrievalURI: retrievalURI, registry: registry, meter: &meter)
        let compatibility = try state.inspect(compiled, meter: &meter)
        guard compatibility.isCompatible else { throw JSONSchemaProviderFailure.incompatible(compatibility) }
        try meter.retain(JSONLogicalWeights.member * 4)
        var members = [JSONMember("type", value: .string(isFormat ? "json_schema" : "function")), JSONMember("name", value: .string(name))]
        if let description { try meter.retain(JSONLogicalWeights.member); members.append(.init("description", value: .string(description))) }
        members.append(.init("strict", value: .boolean(true)))
        members.append(.init(isFormat ? "schema" : "parameters", value: raw))
        let value = JSON.object(try JSONObject.indexed(admitted: members, meter: &meter))
        try JSONAdmission.value(value, meter: &meter)
        return value
    }
}
