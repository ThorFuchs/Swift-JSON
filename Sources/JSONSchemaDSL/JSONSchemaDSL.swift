// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONDSLCore
import JSONSchema

// MARK: - Staged keywords

/// The ordered, staged keywords of one schema object.
///
/// Keywords keep their authored order. Grouped keywords (`type`, `required`,
/// `properties`, `$defs`, `patternProperties`, `dependentRequired` and
/// `dependentSchemas`) collect every contribution at the position of their first
/// use. A keyword written twice outside a group is kept twice and rejected as a
/// duplicate member when the document is finalized.
public struct JSONSchemaKeywords: Sendable {
    private enum Entry: Sendable {
        case keyword(String, JSONDSLNode)
        case types
        case required
        case group(String)
    }
    private var entries: [Entry] = []
    private var typeNames: [String] = []
    private var requiredNames: [String] = []
    private var groups: [String: [JSONDSLMember]] = [:]

    /// Creates an empty keyword list, which stages the accepting schema `{}`.
    public init() {}

    /// Appends one keyword with an exact staged value.
    ///
    /// - Parameters:
    ///   - name: The exact keyword, without normalization.
    ///   - value: The exact staged payload; it is not coerced or interpreted.
    public mutating func append(_ name: String, _ value: JSONDSLNode) {
        entries.append(.keyword(name, value))
    }

    /// Adds JSON Schema type names to the single `type` keyword.
    ///
    /// - Parameters:
    ///   - names: Type names in authored order; repeats are kept and rejected by the compiler.
    public mutating func addTypes(_ names: [String]) {
        if !entries.contains(where: { if case .types = $0 { true } else { false } }) {
            entries.append(.types)
        }
        typeNames.append(contentsOf: names)
    }

    /// Adds property names to the single `required` keyword.
    ///
    /// - Parameters:
    ///   - names: Property names in authored order; repeats are kept and rejected by the compiler.
    public mutating func addRequired(_ names: [String]) {
        if !entries.contains(where: { if case .required = $0 { true } else { false } }) {
            entries.append(.required)
        }
        requiredNames.append(contentsOf: names)
    }

    /// Adds one named member to an object-valued keyword such as `properties` or `$defs`.
    ///
    /// - Parameters:
    ///   - keyword: The object-valued keyword that collects the member.
    ///   - member: The named member; repeated names are rejected at finalization.
    public mutating func addMember(to keyword: String, _ member: JSONDSLMember) {
        if groups[keyword] == nil {
            entries.append(.group(keyword))
            groups[keyword] = []
        }
        groups[keyword, default: []].append(member)
    }

    /// The staged schema object.
    public var node: JSONDSLNode {
        var members: [JSONDSLMember] = []
        members.reserveCapacity(entries.count)
        for entry in entries {
            switch entry {
            case .keyword(let name, let value):
                members.append(.init(name, value))
            case .types:
                members.append(
                    .init(
                        "type",
                        typeNames.count == 1
                            ? .literal(.string(typeNames[0]))
                            : .array(typeNames.map { .literal(.string($0)) })))
            case .required:
                members.append(.init("required", .array(requiredNames.map { .literal(.string($0)) })))
            case .group(let keyword):
                members.append(.init(keyword, .object(groups[keyword] ?? [])))
            }
        }
        return .object(members)
    }
}

// MARK: - Protocols

/// Anything that stages one JSON Schema: a typed component, a Boolean schema or a raw schema.
public protocol JSONSchemaRepresentable: Sendable, JSONSchemaNodesContent {
    /// The staged schema, without admission or evaluation.
    var schemaNode: JSONDSLNode { get }
}

extension JSONSchemaRepresentable {
    /// Emits this schema into a composition list; this does not perform admission or evaluation.
    ///
    /// - Parameters:
    ///   - nodes: The unmetered staged subschema list, preserving order.
    public func writeSchemaNodes(to nodes: inout [JSONDSLNode]) { nodes.append(schemaNode) }

    /// Finalizes this schema as a document; only finalization is checked.
    ///
    /// ```swift
    /// let schema = try JSONObjectSchema {
    ///     JSONProperty("name", required: true) { JSONStringSchema().minLength(1) }
    ///     JSONProperty("age") { JSONIntegerSchema().minimum(0) }
    /// }
    /// .additionalProperties(false)
    /// .document()
    /// ```
    ///
    /// - Parameters:
    ///   - limits: Inclusive finite finalization capacities and work quotas; staging is excluded.
    /// - Returns: The admitted schema document.
    /// - Throws: Invalid declarations (including duplicate keywords), resource/configuration failure or cancellation.
    public func document(limits: JSONLimits = .balanced) throws -> JSONSchemaDocument {
        try JSONFailure.checkCancellation()
        try limits.validate()
        return try schemaNode.finalize(limits: limits, domain: .schemaCompilation) { raw, meter in
            try JSONSchemaDocument(raw, meter: &meter)
        }
    }
}

/// A schema object built from typed keyword modifiers.
///
/// Every modifier returns a changed copy, so declarations read like SwiftUI views.
public protocol JSONSchemaComponent: JSONSchemaRepresentable {
    /// The staged keywords of this schema object.
    var keywords: JSONSchemaKeywords { get set }
}

extension JSONSchemaComponent {
    /// The staged schema object.
    public var schemaNode: JSONDSLNode { keywords.node }

    fileprivate func adding(_ name: String, _ value: JSON) -> Self {
        var copy = self
        copy.keywords.append(name, .literal(value))
        return copy
    }
    fileprivate func adding(_ name: String, schema: some JSONSchemaRepresentable) -> Self {
        var copy = self
        copy.keywords.append(name, schema.schemaNode)
        return copy
    }
    fileprivate func adding<Content: JSONSchemaNodesContent>(_ name: String, list content: Content) -> Self {
        var nodes: [JSONDSLNode] = []
        content.writeSchemaNodes(to: &nodes)
        var copy = self
        copy.keywords.append(name, .array(nodes))
        return copy
    }

    // MARK: Identification

    /// Declares `$schema`.
    ///
    /// - Parameters:
    ///   - uri: The exact dialect URI.
    public func schemaURI(_ uri: String) -> Self { adding("$schema", .string(uri)) }
    /// Declares `$id`.
    ///
    /// - Parameters:
    ///   - uri: The exact identifier, resolved by the compiler and never fetched.
    public func identifier(_ uri: String) -> Self { adding("$id", .string(uri)) }
    /// Declares `$anchor`.
    ///
    /// - Parameters:
    ///   - name: The exact plain-name anchor.
    public func anchor(_ name: String) -> Self { adding("$anchor", .string(name)) }
    /// Declares `$dynamicAnchor`.
    ///
    /// - Parameters:
    ///   - name: The exact dynamic anchor name.
    public func dynamicAnchor(_ name: String) -> Self { adding("$dynamicAnchor", .string(name)) }
    /// Declares `$comment`.
    ///
    /// - Parameters:
    ///   - text: A comment for schema maintainers; it has no validation effect.
    public func comment(_ text: String) -> Self { adding("$comment", .string(text)) }
    /// Declares `$vocabulary` for a meta-schema.
    ///
    /// - Parameters:
    ///   - entries: Vocabulary URIs with their required flags, in authored order.
    public func vocabulary(_ entries: [(String, Bool)]) -> Self {
        var copy = self
        copy.keywords.append(
            "$vocabulary", .object(entries.map { JSONDSLMember($0.0, .literal(.boolean($0.1))) }))
        return copy
    }
    /// Adds one named schema to `$defs`.
    ///
    /// - Parameters:
    ///   - name: The definition name, addressed as `#/$defs/<name>`.
    ///   - schema: The definition.
    public func definition(_ name: String, _ schema: some JSONSchemaRepresentable) -> Self {
        var copy = self
        copy.keywords.addMember(to: "$defs", .init(name, schema.schemaNode))
        return copy
    }

    // MARK: Values

    /// Declares `const`.
    ///
    /// - Parameters:
    ///   - value: The only accepted value.
    public func constant(_ value: JSON) -> Self { adding("const", value) }
    /// Declares `enum`.
    ///
    /// - Parameters:
    ///   - values: The accepted values, in authored order.
    public func enumValues(_ values: [JSON]) -> Self { adding("enum", .array(values)) }
    /// Also accepts `null` by adding `"null"` to the `type` keyword.
    public func nullable() -> Self {
        var copy = self
        copy.keywords.addTypes(["null"])
        return copy
    }

    // MARK: Annotations

    /// Declares `title`.
    ///
    /// - Parameters:
    ///   - text: A short title.
    public func title(_ text: String) -> Self { adding("title", .string(text)) }
    /// Declares `description`.
    ///
    /// - Parameters:
    ///   - text: A longer explanation.
    public func description(_ text: String) -> Self { adding("description", .string(text)) }
    /// Declares `default`; it is an annotation and never fills in data.
    ///
    /// - Parameters:
    ///   - value: The documented default value.
    public func defaultValue(_ value: JSON) -> Self { adding("default", value) }
    /// Declares `examples`.
    ///
    /// - Parameters:
    ///   - values: Example values, in authored order.
    public func examples(_ values: [JSON]) -> Self { adding("examples", .array(values)) }
    /// Declares `deprecated`.
    ///
    /// - Parameters:
    ///   - flag: Whether the value is deprecated.
    public func deprecated(_ flag: Bool = true) -> Self { adding("deprecated", .boolean(flag)) }
    /// Declares `readOnly`.
    ///
    /// - Parameters:
    ///   - flag: Whether the value is managed by its owner.
    public func readOnly(_ flag: Bool = true) -> Self { adding("readOnly", .boolean(flag)) }
    /// Declares `writeOnly`.
    ///
    /// - Parameters:
    ///   - flag: Whether the value is never returned by its owner.
    public func writeOnly(_ flag: Bool = true) -> Self { adding("writeOnly", .boolean(flag)) }

    // MARK: Composition

    /// Declares `allOf`.
    ///
    /// - Parameters:
    ///   - content: Subschemas that must all match.
    public func allOf<Content: JSONSchemaNodesContent>(@JSONContentBuilder _ content: () -> Content) -> Self {
        adding("allOf", list: content())
    }
    /// Declares `anyOf`.
    ///
    /// - Parameters:
    ///   - content: Subschemas of which at least one must match.
    public func anyOf<Content: JSONSchemaNodesContent>(@JSONContentBuilder _ content: () -> Content) -> Self {
        adding("anyOf", list: content())
    }
    /// Declares `oneOf`.
    ///
    /// - Parameters:
    ///   - content: Subschemas of which exactly one must match.
    public func oneOf<Content: JSONSchemaNodesContent>(@JSONContentBuilder _ content: () -> Content) -> Self {
        adding("oneOf", list: content())
    }
    /// Declares `not`.
    ///
    /// - Parameters:
    ///   - schema: A subschema that must not match.
    public func not(_ schema: some JSONSchemaRepresentable) -> Self { adding("not", schema: schema) }
    /// Declares `if`, and `then` or `else` where given.
    ///
    /// - Parameters:
    ///   - condition: The `if` subschema.
    ///   - then: The subschema applied when the condition matches.
    ///   - otherwise: The subschema applied when it does not.
    public func conditional(
        if condition: some JSONSchemaRepresentable,
        then: (any JSONSchemaRepresentable)? = nil,
        else otherwise: (any JSONSchemaRepresentable)? = nil
    ) -> Self {
        var copy = adding("if", schema: condition)
        if let then { copy.keywords.append("then", then.schemaNode) }
        if let otherwise { copy.keywords.append("else", otherwise.schemaNode) }
        return copy
    }
    /// Declares `$ref` next to other keywords.
    ///
    /// - Parameters:
    ///   - uri: The exact reference, resolved by the compiler and never fetched.
    public func reference(_ uri: String) -> Self { adding("$ref", .string(uri)) }
    /// Declares `$dynamicRef`.
    ///
    /// - Parameters:
    ///   - uri: The exact dynamic reference.
    public func dynamicReference(_ uri: String) -> Self { adding("$dynamicRef", .string(uri)) }

    // MARK: Escape hatch

    /// Preserves any keyword exactly; the compiler decides whether it is admitted.
    ///
    /// Use it for extension metadata (`x-…`) and vocabularies the typed modifiers don't cover.
    ///
    /// - Parameters:
    ///   - name: The exact keyword.
    ///   - exactValue: The exact value; it is not coerced or interpreted.
    public func keyword(_ name: String, _ exactValue: JSON) -> Self { adding(name, exactValue) }
    /// Preserves any keyword whose value is a schema.
    ///
    /// - Parameters:
    ///   - name: The exact keyword.
    ///   - schema: The subschema value.
    public func keyword(_ name: String, schema: some JSONSchemaRepresentable) -> Self {
        adding(name, schema: schema)
    }
}

// MARK: - Untyped schemas

/// A schema without a `type`: `{}` accepts every value until modifiers narrow it.
///
/// It offers every keyword modifier without adding `type`, for subschemas such as
/// `propertyNames`, `if` or `dependentSchemas` that constrain values of any type.
///
/// ```swift
/// JSONAnySchema().enumValues([.string("a"), .number(1)])
/// ```
public struct JSONAnySchema: JSONStringKeywords, JSONNumericKeywords, JSONArrayKeywords, JSONObjectKeywords {
    /// The staged keywords of this schema object.
    public var keywords = JSONSchemaKeywords()
    /// Creates the accepting schema `{}`.
    public init() {}
}

/// The Boolean schema `true` or `false`.
public struct JSONBooleanLiteralSchema: JSONSchemaRepresentable {
    /// Whether every value is accepted (`true`) or rejected (`false`).
    public let allowsAll: Bool
    /// Creates a Boolean schema.
    ///
    /// - Parameters:
    ///   - allowsAll: True for the accepting schema, false for the rejecting one.
    public init(_ allowsAll: Bool) { self.allowsAll = allowsAll }
    /// The staged Boolean schema.
    public var schemaNode: JSONDSLNode { .literal(.boolean(allowsAll)) }
}

/// An exact schema value written as JSON, for content kept outside the typed vocabulary.
public struct JSONRawSchema: JSONSchemaRepresentable {
    /// The exact schema value.
    public let value: JSON
    /// Stores an exact schema value; the compiler decides whether it is admitted.
    ///
    /// - Parameters:
    ///   - value: The exact schema object or Boolean.
    public init(_ value: JSON) { self.value = value }
    /// The staged schema value.
    public var schemaNode: JSONDSLNode { .literal(value) }
}

/// A `$ref` to another schema.
///
/// ```swift
/// JSONReference("#/$defs/address")
/// ```
public struct JSONReference: JSONStringKeywords, JSONNumericKeywords, JSONArrayKeywords, JSONObjectKeywords {
    /// The staged keywords of this schema object.
    public var keywords = JSONSchemaKeywords()
    /// Creates a reference.
    ///
    /// - Parameters:
    ///   - uri: The exact reference, resolved by the compiler and never fetched.
    public init(_ uri: String) { keywords.append("$ref", .literal(.string(uri))) }
}

/// `anyOf`: at least one subschema must match.
public struct JSONAnyOf: JSONStringKeywords, JSONNumericKeywords, JSONArrayKeywords, JSONObjectKeywords {
    /// The staged keywords of this schema object.
    public var keywords = JSONSchemaKeywords()
    /// Creates an `anyOf` schema.
    ///
    /// - Parameters:
    ///   - content: The alternatives, in authored order.
    public init<Content: JSONSchemaNodesContent>(@JSONContentBuilder _ content: () -> Content) {
        keywords = JSONAnySchema().anyOf(content).keywords
    }
}

/// `oneOf`: exactly one subschema must match.
public struct JSONOneOf: JSONStringKeywords, JSONNumericKeywords, JSONArrayKeywords, JSONObjectKeywords {
    /// The staged keywords of this schema object.
    public var keywords = JSONSchemaKeywords()
    /// Creates a `oneOf` schema.
    ///
    /// - Parameters:
    ///   - content: The alternatives, in authored order.
    public init<Content: JSONSchemaNodesContent>(@JSONContentBuilder _ content: () -> Content) {
        keywords = JSONAnySchema().oneOf(content).keywords
    }
}

/// `allOf`: every subschema must match.
public struct JSONAllOf: JSONStringKeywords, JSONNumericKeywords, JSONArrayKeywords, JSONObjectKeywords {
    /// The staged keywords of this schema object.
    public var keywords = JSONSchemaKeywords()
    /// Creates an `allOf` schema.
    ///
    /// - Parameters:
    ///   - content: The subschemas, in authored order.
    public init<Content: JSONSchemaNodesContent>(@JSONContentBuilder _ content: () -> Content) {
        keywords = JSONAnySchema().allOf(content).keywords
    }
}

// MARK: - Scalars

/// A named `format` value; any other name is written as a string literal.
public struct JSONStringFormat: RawRepresentable, Hashable, Sendable, ExpressibleByStringLiteral {
    /// The exact format name.
    public let rawValue: String
    /// Creates a format.
    ///
    /// - Parameters:
    ///   - rawValue: The exact format name.
    public init(rawValue: String) { self.rawValue = rawValue }
    /// Creates a format from a string literal.
    ///
    /// - Parameters:
    ///   - value: The exact format name.
    public init(stringLiteral value: String) { rawValue = value }
    /// RFC 3339 `date-time`.
    public static let dateTime: Self = "date-time"
    /// RFC 3339 `date`.
    public static let date: Self = "date"
    /// RFC 3339 `time`.
    public static let time: Self = "time"
    /// ISO 8601 `duration`.
    public static let duration: Self = "duration"
    /// `email`.
    public static let email: Self = "email"
    /// `hostname`.
    public static let hostname: Self = "hostname"
    /// `ipv4`.
    public static let ipv4: Self = "ipv4"
    /// `ipv6`.
    public static let ipv6: Self = "ipv6"
    /// `uri`.
    public static let uri: Self = "uri"
    /// `uri-reference`.
    public static let uriReference: Self = "uri-reference"
    /// `uuid`.
    public static let uuid: Self = "uuid"
    /// `regex`.
    public static let regex: Self = "regex"
    /// `json-pointer`.
    public static let jsonPointer: Self = "json-pointer"
}

/// `"type": "string"` with string keywords.
///
/// ```swift
/// JSONStringSchema().minLength(1).format(.email)
/// ```
public struct JSONStringSchema: JSONStringKeywords {
    /// The staged keywords of this schema object.
    public var keywords = JSONSchemaKeywords()
    /// Creates a string schema.
    public init() { keywords.addTypes(["string"]) }

}

/// String keywords, offered by ``JSONStringSchema`` and ``JSONAnySchema``.
public protocol JSONStringKeywords: JSONSchemaComponent {}

extension JSONStringKeywords {
    /// Declares `minLength` in Unicode scalars.
    ///
    /// - Parameters:
    ///   - count: The smallest accepted length.
    public func minLength(_ count: Int) -> Self { adding("minLength", .number(JSONNumber(integer: count))) }
    /// Declares `maxLength` in Unicode scalars.
    ///
    /// - Parameters:
    ///   - count: The largest accepted length.
    public func maxLength(_ count: Int) -> Self { adding("maxLength", .number(JSONNumber(integer: count))) }
    /// Declares `pattern` (I-Regexp, unanchored).
    ///
    /// - Parameters:
    ///   - expression: The exact regular expression.
    public func pattern(_ expression: String) -> Self { adding("pattern", .string(expression)) }
    /// Declares `format`; whether it is asserted is the validator's policy.
    ///
    /// - Parameters:
    ///   - format: The format name.
    public func format(_ format: JSONStringFormat) -> Self { adding("format", .string(format.rawValue)) }
    /// Declares `enum` with string values.
    ///
    /// - Parameters:
    ///   - values: The accepted strings, in authored order.
    public func enumValues(_ values: String...) -> Self { enumValues(values.map(JSON.string)) }
    /// Declares `contentEncoding`.
    ///
    /// - Parameters:
    ///   - encoding: The encoding name, such as `base64`.
    public func contentEncoding(_ encoding: String) -> Self { adding("contentEncoding", .string(encoding)) }
    /// Declares `contentMediaType`.
    ///
    /// - Parameters:
    ///   - mediaType: The media type, such as `application/json`.
    public func contentMediaType(_ mediaType: String) -> Self {
        adding("contentMediaType", .string(mediaType))
    }
    /// Declares `contentSchema`.
    ///
    /// - Parameters:
    ///   - schema: The schema of the decoded content.
    public func contentSchema(_ schema: some JSONSchemaRepresentable) -> Self {
        keyword("contentSchema", schema: schema)
    }
}

/// Numeric keywords, offered by ``JSONNumberSchema``, ``JSONIntegerSchema`` and ``JSONAnySchema``.
public protocol JSONNumericKeywords: JSONSchemaComponent {}

extension JSONNumericKeywords {
    /// Declares `minimum`. Integer literals work directly; write decimals as `JSONNumber`.
    ///
    /// - Parameters:
    ///   - value: The smallest accepted value.
    public func minimum(_ value: JSONNumber) -> Self { adding("minimum", .number(value)) }
    /// Declares `maximum`.
    ///
    /// - Parameters:
    ///   - value: The largest accepted value.
    public func maximum(_ value: JSONNumber) -> Self { adding("maximum", .number(value)) }
    /// Declares `exclusiveMinimum`.
    ///
    /// - Parameters:
    ///   - value: Accepted values are greater than this.
    public func exclusiveMinimum(_ value: JSONNumber) -> Self { adding("exclusiveMinimum", .number(value)) }
    /// Declares `exclusiveMaximum`.
    ///
    /// - Parameters:
    ///   - value: Accepted values are less than this.
    public func exclusiveMaximum(_ value: JSONNumber) -> Self { adding("exclusiveMaximum", .number(value)) }
    /// Declares `multipleOf`.
    ///
    /// - Parameters:
    ///   - value: A positive divisor.
    public func multipleOf(_ value: JSONNumber) -> Self { adding("multipleOf", .number(value)) }
}

/// `"type": "number"` with numeric keywords.
public struct JSONNumberSchema: JSONNumericKeywords {
    /// The staged keywords of this schema object.
    public var keywords = JSONSchemaKeywords()
    /// Creates a number schema.
    public init() { keywords.addTypes(["number"]) }
}

/// `"type": "integer"` with numeric keywords.
public struct JSONIntegerSchema: JSONNumericKeywords {
    /// The staged keywords of this schema object.
    public var keywords = JSONSchemaKeywords()
    /// Creates an integer schema.
    public init() { keywords.addTypes(["integer"]) }
}

/// `"type": "boolean"`.
public struct JSONBooleanSchema: JSONSchemaComponent {
    /// The staged keywords of this schema object.
    public var keywords = JSONSchemaKeywords()
    /// Creates a Boolean-type schema.
    public init() { keywords.addTypes(["boolean"]) }
}

/// `"type": "null"`.
public struct JSONNullSchema: JSONSchemaComponent {
    /// The staged keywords of this schema object.
    public var keywords = JSONSchemaKeywords()
    /// Creates a null-type schema.
    public init() { keywords.addTypes(["null"]) }
}

// MARK: - Arrays

/// `"type": "array"` with array keywords.
///
/// ```swift
/// JSONArraySchema(of: JSONStringSchema()).minItems(1).uniqueItems()
/// ```
public struct JSONArraySchema: JSONArrayKeywords {
    /// The staged keywords of this schema object.
    public var keywords = JSONSchemaKeywords()
    /// Creates an array schema without an `items` constraint.
    public init() { keywords.addTypes(["array"]) }
    /// Creates an array schema whose elements match one schema.
    ///
    /// - Parameters:
    ///   - items: The `items` schema.
    public init(of items: some JSONSchemaRepresentable) {
        keywords.addTypes(["array"])
        keywords.append("items", items.schemaNode)
    }

}

/// Array keywords, offered by ``JSONArraySchema`` and ``JSONAnySchema``.
public protocol JSONArrayKeywords: JSONSchemaComponent {}

extension JSONArrayKeywords {
    /// Declares `items`.
    ///
    /// - Parameters:
    ///   - schema: The schema for elements after `prefixItems`.
    public func items(_ schema: some JSONSchemaRepresentable) -> Self { keyword("items", schema: schema) }
    /// Declares `items` as a Boolean schema; `false` forbids elements after `prefixItems`.
    ///
    /// - Parameters:
    ///   - allowsAll: Whether further elements are accepted.
    public func items(allowsAll: Bool) -> Self { adding("items", .boolean(allowsAll)) }
    /// Declares `prefixItems`.
    ///
    /// - Parameters:
    ///   - content: One schema per leading position.
    public func prefixItems<Content: JSONSchemaNodesContent>(
        @JSONContentBuilder _ content: () -> Content
    ) -> Self {
        var nodes: [JSONDSLNode] = []
        content().writeSchemaNodes(to: &nodes)
        var copy = self
        copy.keywords.append("prefixItems", .array(nodes))
        return copy
    }
    /// Declares `contains`.
    ///
    /// - Parameters:
    ///   - schema: A schema that some elements must match.
    public func contains(_ schema: some JSONSchemaRepresentable) -> Self { keyword("contains", schema: schema) }
    /// Declares `minContains`.
    ///
    /// - Parameters:
    ///   - count: The fewest elements that match `contains`.
    public func minContains(_ count: Int) -> Self { adding("minContains", .number(JSONNumber(integer: count))) }
    /// Declares `maxContains`.
    ///
    /// - Parameters:
    ///   - count: The most elements that match `contains`.
    public func maxContains(_ count: Int) -> Self { adding("maxContains", .number(JSONNumber(integer: count))) }
    /// Declares `minItems`.
    ///
    /// - Parameters:
    ///   - count: The smallest accepted length.
    public func minItems(_ count: Int) -> Self { adding("minItems", .number(JSONNumber(integer: count))) }
    /// Declares `maxItems`.
    ///
    /// - Parameters:
    ///   - count: The largest accepted length.
    public func maxItems(_ count: Int) -> Self { adding("maxItems", .number(JSONNumber(integer: count))) }
    /// Declares `uniqueItems`.
    ///
    /// - Parameters:
    ///   - flag: Whether elements must be distinct.
    public func uniqueItems(_ flag: Bool = true) -> Self { adding("uniqueItems", .boolean(flag)) }
    /// Declares `unevaluatedItems`.
    ///
    /// - Parameters:
    ///   - schema: The schema for elements no other keyword evaluated.
    public func unevaluatedItems(_ schema: some JSONSchemaRepresentable) -> Self {
        keyword("unevaluatedItems", schema: schema)
    }
    /// Declares `unevaluatedItems` as a Boolean schema.
    ///
    /// - Parameters:
    ///   - allowsAll: Whether unevaluated elements are accepted.
    public func unevaluatedItems(allowsAll: Bool) -> Self { adding("unevaluatedItems", .boolean(allowsAll)) }
}

// MARK: - Objects

/// One entry of `properties`, optionally also listed in `required`.
///
/// ```swift
/// JSONProperty("email", required: true) { JSONStringSchema().format(.email) }
/// ```
public struct JSONProperty: Sendable, JSONSchemaPropertiesContent {
    /// The literal property name.
    public let name: String
    /// Whether the name is added to `required`.
    public let isRequired: Bool
    /// The staged property schema.
    public let schemaNode: JSONDSLNode
    /// Declares a property.
    ///
    /// - Parameters:
    ///   - name: The literal property name, without path parsing.
    ///   - required: Whether the object must contain the property.
    ///   - schema: The property schema.
    public init(
        _ name: String, required: Bool = false, _ schema: () -> some JSONSchemaRepresentable
    ) {
        self.name = name
        isRequired = required
        schemaNode = schema().schemaNode
    }
    /// Emits the property into trusted staging; this does not perform admission or evaluation.
    ///
    /// - Parameters:
    ///   - members: The unmetered ordered staging buffer.
    public func writeSchemaProperties(to members: inout [JSONDSLMember]) {
        members.append(.init(name, schemaNode))
        if isRequired { members.append(.init(Self.requiredMarker + name, .literal(.null))) }
    }
    // Carries `required` through the shared builder; never emitted, since a NUL-prefixed key can't be authored here.
    static let requiredMarker = "\u{0}required\u{0}"
}

/// `"type": "object"` with properties and object keywords.
///
/// ```swift
/// JSONObjectSchema {
///     JSONProperty("id", required: true) { JSONIntegerSchema() }
///     if includeTags { JSONProperty("tags") { JSONArraySchema(of: JSONStringSchema()) } }
/// }
/// .additionalProperties(false)
/// ```
public struct JSONObjectSchema: JSONObjectKeywords {
    /// The staged keywords of this schema object.
    public var keywords = JSONSchemaKeywords()
    /// Creates an object schema without properties.
    public init() { keywords.addTypes(["object"]) }
    /// Creates an object schema from properties.
    ///
    /// - Parameters:
    ///   - content: The properties, in authored order.
    public init<Content: JSONSchemaPropertiesContent>(@JSONContentBuilder _ content: () -> Content) {
        keywords.addTypes(["object"])
        var members: [JSONDSLMember] = []
        content().writeSchemaProperties(to: &members)
        var required: [String] = []
        for member in members {
            if member.key.hasPrefix(JSONProperty.requiredMarker) {
                required.append(String(member.key.dropFirst(JSONProperty.requiredMarker.count)))
            } else {
                keywords.addMember(to: "properties", member)
            }
        }
        if !required.isEmpty { keywords.addRequired(required) }
    }

}

/// Object keywords, offered by ``JSONObjectSchema`` and ``JSONAnySchema``.
public protocol JSONObjectKeywords: JSONSchemaComponent {}

extension JSONObjectKeywords {
    /// Adds one property.
    ///
    /// - Parameters:
    ///   - name: The literal property name.
    ///   - required: Whether the object must contain the property.
    ///   - schema: The property schema.
    public func property(_ name: String, required: Bool = false, _ schema: some JSONSchemaRepresentable) -> Self {
        var copy = self
        copy.keywords.addMember(to: "properties", .init(name, schema.schemaNode))
        if required { copy.keywords.addRequired([name]) }
        return copy
    }
    /// Adds names to `required`.
    ///
    /// - Parameters:
    ///   - names: Property names the object must contain.
    public func required(_ names: String...) -> Self {
        var copy = self
        copy.keywords.addRequired(names)
        return copy
    }
    /// Declares `additionalProperties`.
    ///
    /// - Parameters:
    ///   - schema: The schema for properties not named in `properties` or `patternProperties`.
    public func additionalProperties(_ schema: some JSONSchemaRepresentable) -> Self {
        keyword("additionalProperties", schema: schema)
    }
    /// Declares `additionalProperties` as a Boolean schema; `false` closes the object.
    ///
    /// - Parameters:
    ///   - allowsAll: Whether other properties are accepted.
    public func additionalProperties(_ allowsAll: Bool) -> Self { adding("additionalProperties", .boolean(allowsAll)) }
    /// Declares `unevaluatedProperties`.
    ///
    /// - Parameters:
    ///   - schema: The schema for properties no other keyword evaluated.
    public func unevaluatedProperties(_ schema: some JSONSchemaRepresentable) -> Self {
        keyword("unevaluatedProperties", schema: schema)
    }
    /// Declares `unevaluatedProperties` as a Boolean schema.
    ///
    /// - Parameters:
    ///   - allowsAll: Whether unevaluated properties are accepted.
    public func unevaluatedProperties(_ allowsAll: Bool) -> Self {
        adding("unevaluatedProperties", .boolean(allowsAll))
    }
    /// Adds one entry to `patternProperties`.
    ///
    /// - Parameters:
    ///   - pattern: An I-Regexp matched against property names.
    ///   - schema: The schema for matching properties.
    public func patternProperty(_ pattern: String, _ schema: some JSONSchemaRepresentable) -> Self {
        var copy = self
        copy.keywords.addMember(to: "patternProperties", .init(pattern, schema.schemaNode))
        return copy
    }
    /// Declares `propertyNames`.
    ///
    /// - Parameters:
    ///   - schema: The schema every property name must match.
    public func propertyNames(_ schema: some JSONSchemaRepresentable) -> Self {
        keyword("propertyNames", schema: schema)
    }
    /// Declares `minProperties`.
    ///
    /// - Parameters:
    ///   - count: The fewest accepted properties.
    public func minProperties(_ count: Int) -> Self { adding("minProperties", .number(JSONNumber(integer: count))) }
    /// Declares `maxProperties`.
    ///
    /// - Parameters:
    ///   - count: The most accepted properties.
    public func maxProperties(_ count: Int) -> Self { adding("maxProperties", .number(JSONNumber(integer: count))) }
    /// Adds one entry to `dependentRequired`.
    ///
    /// - Parameters:
    ///   - name: The property that triggers the requirement.
    ///   - names: Properties required when `name` is present.
    public func dependentRequired(_ name: String, requires names: [String]) -> Self {
        var copy = self
        copy.keywords.addMember(
            to: "dependentRequired", .init(name, .array(names.map { .literal(.string($0)) })))
        return copy
    }
    /// Adds one entry to `dependentSchemas`.
    ///
    /// - Parameters:
    ///   - name: The property that triggers the schema.
    ///   - schema: The schema applied to the whole object when `name` is present.
    public func dependentSchema(_ name: String, _ schema: some JSONSchemaRepresentable) -> Self {
        var copy = self
        copy.keywords.addMember(to: "dependentSchemas", .init(name, schema.schemaNode))
        return copy
    }
}
