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
    /// it is one flat Responses function tool. For ``JSONSchemaProviderProfile/anthropicMessagesToolV1``
    /// it is one element of Messages `tools`, for ``JSONSchemaProviderProfile/mcpToolV1`` one tool of a
    /// `tools/list` result. A profile without a name throws ``JSONSchemaProviderFailure/invalidMetadata``;
    /// use ``fragment(_:registry:)`` for it.
    /// - Parameters:
    ///   - schema: Original exact schema; incompatible declarations are never lowered.
    ///   - name: Nonempty ASCII letters/digits/underscore/dash, at most 64 bytes for OpenAI and
    ///     128 for Anthropic and the Model Context Protocol, which also allows dots.
    ///   - description: Optional exact description under finite metadata limits.
    ///   - registry: Explicit offline resources; no external bundling is performed.
    /// - Returns: Native JSON with the original schema, and strict true where the provider has that member.
    /// - Throws: Profile/metadata errors, incompatible report, native error, resource failure or cancellation.
    public func fragment(_ schema: JSONSchemaDocument, name: String, description: String? = nil, registry: JSONSchemaRegistry = .empty) throws -> JSON {
        try fragmentReport(schema, name: name, description: description, registry: registry).result
    }
    /// Returns the request fragment of a profile that has no name, see ``JSONSchemaProviderProfile/isNamed``.
    ///
    /// For ``JSONSchemaProviderProfile/anthropicMessagesFormatV1`` this is the object at Messages
    /// `output_config.format`; for ``JSONSchemaProviderProfile/geminiInteractionsFormatV1`` it is the
    /// one at Interactions `response_format`.
    /// - Parameters:
    ///   - schema: Original exact schema; incompatible declarations are never lowered.
    ///   - registry: Explicit offline resources; no external bundling is performed.
    /// - Returns: Native JSON with the original schema.
    /// - Throws: `invalidMetadata` for a profile that needs a name, incompatible report, native error, resource failure or cancellation.
    public func fragment(_ schema: JSONSchemaDocument, registry: JSONSchemaRegistry = .empty) throws -> JSON {
        try fragmentReport(schema, name: nil, registry: registry).result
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
    package func fragmentReport(_ schema: JSONSchemaDocument, name: String?, description: String? = nil, registry: JSONSchemaRegistry = .empty) throws -> JSONOperationReport<JSON> {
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
    /// Serializes the fragment of a profile that has no name with the native preserved-number writer.
    /// - Parameters:
    ///   - schema: Exact admitted source schema.
    ///   - registry: Explicit immutable offline resources.
    /// - Returns: UTF-8 bytes; this is not an HTTP request body wrapper.
    /// - Throws: `invalidMetadata` for a profile that needs a name, strict rejection or operational/configuration failure.
    public func fragmentBytes(_ schema: JSONSchemaDocument, registry: JSONSchemaRegistry = .empty) throws -> [UInt8] {
        try fragmentBytesReport(schema, name: nil, registry: registry).result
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
    package func fragmentBytesReport(_ schema: JSONSchemaDocument, name: String?, description: String? = nil, registry: JSONSchemaRegistry = .empty) throws -> JSONOperationReport<[UInt8]> {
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
    package func prepare(_ raw: JSON, name: String?, description: String?, registry: JSONSchemaRegistry,
                         retrievalURI: JSONSchemaURI? = nil, meter: inout JSONWorkMeter) throws -> JSON {
        try validate(); try meter.checkpoint()
        // A name the request has no place for is refused, not dropped.
        guard profile.isNamed == (name != nil), profile.isNamed || description == nil else { throw JSONSchemaProviderFailure.invalidMetadata }
        var state = JSONSchemaProviderInspection(profile: profile, limits: limits)
        if let name {
            try state.metadataText(name, meter: &meter)
            for _ in name.utf8 { try meter.work() }
            guard profile.accepts(name: name) else { throw JSONSchemaProviderFailure.invalidMetadata }
            try JSONAdmission.text(name, key: false, meter: &meter)
        }
        if let description { try state.metadataText(description, meter: &meter); try JSONAdmission.text(description, key: false, meter: &meter) }
        let compiled = try JSONSchemaCompiler(options: .init(limits: meter.limits)).compile(raw, retrievalURI: retrievalURI, registry: registry, meter: &meter)
        let compatibility = try state.inspect(compiled, meter: &meter)
        guard compatibility.isCompatible else { throw JSONSchemaProviderFailure.incompatible(compatibility) }
        try meter.retain(JSONLogicalWeights.member * 5)
        // The members around name and description, in the order of the providers' examples.
        let leading: [JSONMember], trailing: [JSONMember]
        switch profile {
        case .openAIResponsesFormatV1: (leading, trailing) = ([.init("type", value: "json_schema")], [.init("strict", value: true), .init("schema", value: raw)])
        case .openAIResponsesFunctionV1: (leading, trailing) = ([.init("type", value: "function")], [.init("strict", value: true), .init("parameters", value: raw)])
        case .anthropicMessagesFormatV1: (leading, trailing) = ([.init("type", value: "json_schema")], [.init("schema", value: raw)])
        case .anthropicMessagesToolV1: (leading, trailing) = ([], [.init("strict", value: true), .init("input_schema", value: raw)])
        case .geminiInteractionsFormatV1: (leading, trailing) = ([.init("type", value: "text"), .init("mime_type", value: "application/json")], [.init("schema", value: raw)])
        case .mcpToolV1: (leading, trailing) = ([], [.init("inputSchema", value: raw)])
        default: throw JSONSchemaProviderFailure.unsupportedProfile
        }
        var members = leading
        if let name { members.append(.init("name", value: .string(name))) }
        if let description { members.append(.init("description", value: .string(description))) }
        members += trailing
        let value = JSON.object(try JSONObject.indexed(admitted: members, meter: &meter))
        try JSONAdmission.value(value, meter: &meter)
        return value
    }
}
