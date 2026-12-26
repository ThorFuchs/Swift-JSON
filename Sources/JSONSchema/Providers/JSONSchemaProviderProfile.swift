// SPDX-License-Identifier: Apache-2.0
import JSON

/// A frozen provider profile: provider, API purpose and rule revision.
///
/// Profiles are local checks, never a remote acceptance guarantee. The type is open so
/// later releases can add profiles for further providers without breaking `switch`
/// statements; ``JSONProviderSchema`` throws ``JSONSchemaProviderFailure/unsupportedProfile``
/// for a spelling this release does not implement.
public struct JSONSchemaProviderProfile: RawRepresentable, Hashable, Sendable, CustomStringConvertible {
    /// The stable spelling, `<provider>.<api>.<purpose>.<version>`.
    public let rawValue: String
    /// Creates a profile from its stable spelling; unknown spellings stay representable.
    /// - Parameter rawValue: The stable spelling, such as a profile added by a later release.
    public init(rawValue: String) { self.rawValue = rawValue }
    /// The stable spelling.
    public var description: String { rawValue }
    /// Contents of OpenAI Responses `text.format`, using the documented base-model subset.
    public static let openAIResponsesFormatV1 = Self(rawValue: "openai.responses.text-format.v1")
    /// One OpenAI Responses function tool, using the documented base-model subset.
    public static let openAIResponsesFunctionV1 = Self(rawValue: "openai.responses.function.v1")
    /// Contents of Anthropic Messages `output_config.format`, using the documented subset.
    public static let anthropicMessagesFormatV1 = Self(rawValue: "anthropic.messages.output-format.v1")
    /// One Anthropic Messages tool with `strict: true`, using the documented subset.
    public static let anthropicMessagesToolV1 = Self(rawValue: "anthropic.messages.strict-tool.v1")
    /// Contents of Gemini Interactions `response_format`, using the documented subset.
    public static let geminiInteractionsFormatV1 = Self(rawValue: "gemini.interactions.response-format.v1")
    /// One Model Context Protocol tool definition with its `inputSchema`.
    public static let mcpToolV1 = Self(rawValue: "mcp.tools.definition.v1")
    /// The profiles this release implements.
    public static var supported: [Self] {
        [.openAIResponsesFormatV1, .openAIResponsesFunctionV1, .anthropicMessagesFormatV1, .anthropicMessagesToolV1,
         .geminiInteractionsFormatV1, .mcpToolV1]
    }
    /// Whether this release implements the profile's rules.
    public var isSupported: Bool { Self.supported.contains(self) }
    /// The policy revision; changing provider documentation never changes a profile at runtime.
    ///
    /// It starts with the date on which the documentation was read; for the Model Context
    /// Protocol it is the version of the specification.
    public var revision: String {
        switch self {
        case .openAIResponsesFormatV1, .openAIResponsesFunctionV1: "2026-10-15.v1"
        case .anthropicMessagesFormatV1, .anthropicMessagesToolV1, .geminiInteractionsFormatV1: "2026-12-26.v1"
        case .mcpToolV1: "2026-07-28.v1"
        default: "unknown"
        }
    }
    /// The provider described by these local rules: the spelling's first component.
    public var provider: String { String(rawValue.prefix { $0 != "." }) }
    /// Qualified capability category; fine-tuned and unspecified model behavior is not inferred.
    public var capabilityCategory: String {
        switch self {
        case .openAIResponsesFormatV1, .openAIResponsesFunctionV1: "documented-base-model-subset"
        case .anthropicMessagesFormatV1, .anthropicMessagesToolV1, .geminiInteractionsFormatV1: "documented-subset"
        case .mcpToolV1: "protocol-specification"
        default: "unknown"
        }
    }
    /// Whether the fragment carries a name and an optional description.
    ///
    /// Formats of Anthropic and Gemini have no place for them; use
    /// ``JSONProviderSchema/fragment(_:registry:)`` there.
    public var isNamed: Bool { self != .anthropicMessagesFormatV1 && self != .geminiInteractionsFormatV1 }
    /// The documented name rules. Model Context Protocol only recommends its rule, which
    /// this local check applies.
    package func accepts(name: String) -> Bool {
        let isOpenAI = self == .openAIResponsesFormatV1 || self == .openAIResponsesFunctionV1
        return (1...(isOpenAI ? 64 : 128)).contains(name.utf8.count) && name.utf8.allSatisfy {
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 95 || $0 == 45 || $0 == 46 && self == .mcpToolV1
        }
    }
    var requiresObjectRoot: Bool { self == .anthropicMessagesToolV1 || self == .mcpToolV1 }
}

/// Additional finite admission capacities; existing JSON limits also apply cumulatively.
public struct JSONSchemaProviderLimits: Sendable {
    /// Native compilation, text, diagnostic, output and logical retention limits.
    public var json: JSONLimits
    /// Caller-schema graph nodes, excluding native meta-schema bootstrap nodes.
    public var schemaNodes: UInt64
    /// Caller-schema child and reference edges, without recursive expansion.
    public var referenceEdges: UInt64
    /// Immediate declarations across checked caller-schema nodes.
    public var declarations: UInt64
    /// UTF-8 bytes of envelope and schema title/description metadata.
    public var metadataBytes: UInt64
    /// Creates finite capacities. Zero forbids use; invalid capacities throw at operation entry.
    /// - Parameters:
    ///   - json: Native limits shared by every owned phase.
    ///   - schemaNodes: Maximum inspected schema nodes.
    ///   - referenceEdges: Maximum inspected child/reference edges.
    ///   - declarations: Maximum inspected keyword declarations.
    ///   - metadataBytes: Maximum UTF-8 metadata bytes.
    public init(json: JSONLimits = .balanced, schemaNodes: UInt64 = 10_000,
                referenceEdges: UInt64 = 20_000, declarations: UInt64 = 100_000,
                metadataBytes: UInt64 = 262_144) {
        self.json = json; self.schemaNodes = schemaNodes; self.referenceEdges = referenceEdges
        self.declarations = declarations; self.metadataBytes = metadataBytes
    }
    /// Finite default policy; logical byte capacities are not process RSS guarantees.
    public static var balanced: Self { .init() }
    /// Smaller finite local capacities.
    public static var conservative: Self { .init(json: .conservative, schemaNodes: 2_000, referenceEdges: 4_000, declarations: 20_000, metadataBytes: 32_768) }
    /// Larger finite local capacities; provider ceilings remain unchanged.
    public static var offline: Self { .init(json: .offline, schemaNodes: 100_000, referenceEdges: 200_000, declarations: 1_000_000, metadataBytes: 1_048_576) }
    package func validate() throws {
        try json.validate()
        for cap in [schemaNodes, referenceEdges, declarations, metadataBytes] {
            guard cap < UInt64.max else { throw JSONSchemaProviderFailure.invalidConfiguration }
        }
    }
}

/// Additional provider-operation accounting; these do not redefine the 49 native metrics.
public enum JSONSchemaProviderMetric: String, Sendable {
    /// Number of caller-schema nodes inspected.
    case schemaNodes
    /// Number of caller-schema child/reference edges inspected.
    case referenceEdges
    /// Number of immediate keyword declarations inspected.
    case declarations
    /// Number of owned UTF-8 metadata bytes admitted.
    case metadataBytes
}

/// Fixed diagnostic codes; rejected payloads are never retained as messages.
public struct JSONSchemaProviderIssueCode: RawRepresentable, Hashable, Sendable, CustomStringConvertible {
    /// The stable spelling of this value.
    public let rawValue: String
    /// Creates a value from its stable spelling; unknown spellings stay representable.
    /// - Parameter rawValue: The stable spelling, such as a code added by a later release.
    public init(rawValue: String) { self.rawValue = rawValue }
    /// The stable spelling.
    public var description: String { rawValue }
    /// The profile needs an object root; a strict Responses schema also allows no root union.
    public static let objectRootRequired = Self(rawValue: "objectRootRequired")
    /// An object must explicitly forbid additional properties.
    public static let closedObjectRequired = Self(rawValue: "closedObjectRequired")
    /// All declared properties must be explicitly required; absence is not rewritten as null.
    public static let allPropertiesRequired = Self(rawValue: "allPropertiesRequired")
    /// The declaration lies outside the documented subset.
    public static let unsupportedKeyword = Self(rawValue: "unsupportedKeyword")
    /// The declaration or combination has not been qualified by this revision.
    public static let unverifiedDeclaration = Self(rawValue: "unverifiedDeclaration")
    /// A format has not been qualified by this profile.
    public static let unsupportedFormat = Self(rawValue: "unsupportedFormat")
    /// External reference export has no qualified bundling policy.
    public static let externalReference = Self(rawValue: "externalReference")
    /// A reference/combinator cycle provides no qualified productive declaration.
    public static let nonProductiveReference = Self(rawValue: "nonProductiveReference")
    /// A frozen provider ceiling or explicitly documented conservative local rule was exceeded.
    public static let profileCapacity = Self(rawValue: "profileCapacity")
    /// A Boolean schema is outside the strict subset, except object closure declarations.
    public static let booleanSchema = Self(rawValue: "booleanSchema")
    /// The service accepts the keyword but does not hold the model to it.
    public static let unenforcedKeyword = Self(rawValue: "unenforcedKeyword")
    /// Keywords that are supported alone are not supported together.
    public static let unsupportedCombination = Self(rawValue: "unsupportedCombination")
    /// A pattern uses regular expression syntax outside the documented subset.
    public static let unsupportedPattern = Self(rawValue: "unsupportedPattern")
    /// The schema refers back to itself in a way the profile does not support.
    public static let recursiveReference = Self(rawValue: "recursiveReference")
}

/// One exact typed schema location and fixed explanation, with no rejected value payload.
public struct JSONSchemaProviderIssue: Sendable {
    /// The bounded reason for incompatibility.
    public let code: JSONSchemaProviderIssueCode
    /// Property keys remain keys; combinator array positions remain indices.
    public let path: [JSONLocationComponent]
    /// Whether the declaration is unverified rather than known unsupported by this revision.
    public let unverified: Bool
    /// Fixed explanation independent of caller-controlled text.
    public var explanation: String {
        switch code {
        case .objectRootRequired: "The root must explicitly declare object type; a strict Responses root also allows no union or reference."
        case .closedObjectRequired: "Every object declaration must explicitly set additionalProperties to false."
        case .allPropertiesRequired: "Every declared property must be required; omitted and nullable have different meanings."
        case .unsupportedKeyword: "This keyword is outside the selected strict subset."
        case .unverifiedDeclaration: "This declaration or combination is not qualified by the selected local revision."
        case .unsupportedFormat: "This format is outside the qualified base-model format list."
        case .externalReference: "External references cannot be exported without a qualified bundling policy."
        case .nonProductiveReference: "A reference/combinator cycle has no qualified productive declaration."
        case .profileCapacity: "A frozen ceiling or conservative UTF-8/declaration-depth rule was exceeded."
        case .booleanSchema: "Boolean schemas are outside this strict subset."
        case .unenforcedKeyword: "The service accepts this keyword without enforcing it; check the value in the application."
        case .unsupportedCombination: "These keywords are not supported together in one schema object."
        case .unsupportedPattern: "Backreferences, look-around and word boundaries are outside the supported pattern syntax."
        case .recursiveReference: "This reference leads back to an enclosing schema in a way the profile does not support."
        default: "This declaration is outside the selected provider profile."
        }
    }
}

/// Completed local compatibility inspection, distinct from native validity and remote service acceptance.
public struct JSONSchemaProviderCompatibility: Sendable {
    /// The frozen provider, API purpose, revision and capability category.
    public let profile: JSONSchemaProviderProfile
    /// Stored bounded issues; truncation never permits strict export.
    public let issues: [JSONSchemaProviderIssue]
    /// True when issue storage was exhausted; the check still completed incompatibly.
    public let truncated: Bool
    /// True only when no unsupported or unverified declaration was observed.
    public let isCompatible: Bool
    /// Number of inspected caller-schema nodes.
    public let checkedSchemaNodes: UInt64
    /// Number of inspected child/reference edges.
    public let checkedReferenceEdges: UInt64
    /// Number of inspected immediate declarations.
    public let checkedDeclarations: UInt64
}

/// Operational/configuration failures and explicit strict-export rejection.
public enum JSONSchemaProviderFailure: Error, Sendable {
    /// A finite local capacity is invalid.
    case invalidConfiguration
    /// The profile's spelling names rules this release does not implement.
    case unsupportedProfile
    /// Endpoint metadata violates the frozen name/metadata policy.
    case invalidMetadata
    /// Native compilation completed, but strict export is incompatible or unverified.
    case incompatible(JSONSchemaProviderCompatibility)
    /// An owned provider capacity failed; no successful partial result is returned.
    case limitExceeded(metric: JSONSchemaProviderMetric, limit: UInt64, attempted: UInt64?)

    /// Projects this error into fixed family/code metadata under a separate finite budget.
    /// The original error remains the authority for specialized associated values.
    /// - Parameters:
    ///   - includeLocation: Opt in to available location metadata; no source is inferred.
    ///   - limits: Finite budget for this projection.
    /// - Throws: Projection resource or configuration failure, or task cancellation.
    public func structuredDiagnostic(includeLocation: Bool = false, limits: JSONLimits = .balanced) throws -> JSONStructuredDiagnostic {
        switch self {
        case .invalidConfiguration: return try JSONStructuredDiagnostic.make(family: "JSONSchemaProviderFailure", category: "operation", code: "invalidConfiguration", includeLocation: includeLocation, limits: limits)
        case .unsupportedProfile: return try JSONStructuredDiagnostic.make(family: "JSONSchemaProviderFailure", category: "operation", code: "unsupportedProfile", includeLocation: includeLocation, limits: limits)
        case .invalidMetadata: return try JSONStructuredDiagnostic.make(family: "JSONSchemaProviderFailure", category: "operation", code: "invalidMetadata", includeLocation: includeLocation, limits: limits)
        case .incompatible: return try JSONStructuredDiagnostic.make(family: "JSONSchemaProviderFailure", category: "operation", code: "incompatible", includeLocation: includeLocation, limits: limits)
        case .limitExceeded(let metric, let limit, let attempted): return try JSONStructuredDiagnostic.make(family: "JSONSchemaProviderFailure", category: "resource", code: "limitExceeded", metric: metric.rawValue, limit: limit, attempted: attempted, includeLocation: includeLocation, limits: limits)
        }
    }
}
