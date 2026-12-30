// SPDX-License-Identifier: Apache-2.0
import JSON

/// A schema adapted to services that demand every property, and the way back for their answers.
///
/// Strict structured output, such as OpenAI's, has no optional properties: every declared
/// property has to be required. This type rewrites a schema for that on request. An optional
/// property becomes required and accepts `null`, which then stands for "absent".
/// ``restore(_:limits:)`` turns an answer to ``document`` back into a value of ``original``.
///
/// An object that declares no properties, such as a tool without parameters, gets the empty
/// `required` these services expect. Nothing else changes, and every change is listed in ``changes``. A schema where the rewrite
/// could alter a rule is refused with its location. ``JSONProviderSchema`` never does any of
/// this by itself; check and export ``document`` with it.
public struct JSONStrictSchema: Sendable {
    /// One rewritten declaration.
    public struct Change: Hashable, Sendable {
        /// What happened to a declaration; unknown spellings stay representable.
        public struct Kind: RawRepresentable, Hashable, Sendable, CustomStringConvertible {
            /// The stable spelling of this value.
            public let rawValue: String
            /// Creates a value from its stable spelling.
            /// - Parameter rawValue: The stable spelling, such as a kind added by a later release.
            public init(rawValue: String) { self.rawValue = rawValue }
            /// The stable spelling.
            public var description: String { rawValue }
            /// An optional property became required and accepts `null` in place of being absent.
            public static let absentAsNull = Self(rawValue: "absentAsNull")
            /// An optional property became required. It accepted `null` before, so its schema and
            /// a `null` in the answer stay as they are.
            public static let requiredNullable = Self(rawValue: "requiredNullable")
            /// An annotation the caller named was removed.
            public static let annotationRemoved = Self(rawValue: "annotationRemoved")
            /// An object without properties received the empty `required` that strict services expect.
            public static let emptyRequiredAdded = Self(rawValue: "emptyRequiredAdded")
        }
        /// What happened to the declaration.
        public let kind: Kind
        /// The location of the property or annotation in the original schema.
        public let path: [JSONLocationComponent]
    }

    /// The schema as the caller declared it.
    public let original: JSONSchemaDocument
    /// The schema for the service.
    public let document: JSONSchemaDocument
    /// Every difference between the two schemas, in declaration order.
    public let changes: [Change]
    private let originalPlan: CompiledJSONSchema
    private let strictPlan: CompiledJSONSchema
    /// Nodes of the original plan whose `null` stands for an absent property.
    private let absent: Set<Int>

    /// Rewrites a schema so that every declared property is required.
    ///
    /// Optional properties are rewritten in every schema reached through `properties`, `items`,
    /// `anyOf` and `$defs`. If there is one, declarations that depend on which properties are
    /// present, or that this type cannot follow on the way back, are refused: `allOf`, `oneOf`,
    /// `not`, `if`, `patternProperties`, `prefixItems`, `minProperties` and their relatives, a
    /// schema for `additionalProperties`, and references to anything but the root or a root
    /// `$defs` entry.
    /// - Parameters:
    ///   - schema: The admitted schema; it is compiled offline without a registry.
    ///   - removing: Names of annotations to leave out, such as the `x-order` that Foundation
    ///     Models writes. Only names that start with `x-` are accepted. They are removed in
    ///     the schemas named above; a property of that name is not touched.
    ///   - limits: Finite inclusive limits for the complete operation.
    /// - Throws: `JSONSchemaCompilationFailure`, ``JSONStrictSchemaFailure`` with the location of
    ///   the first refused declaration, a resource failure, or cancellation.
    public init(_ schema: JSONSchemaDocument, removing: Set<String> = [], limits: JSONLimits = .balanced) throws {
        guard removing.allSatisfy({ $0.hasPrefix("x-") }) else { throw JSONStrictSchemaFailure(.invalidAnnotation) }
        var meter = try JSONWorkMeter(limits: limits, domain: .schemaCompilation)
        let compiler = JSONSchemaCompiler(options: .init(limits: limits))
        let compiled = try compiler.compile(schema, registry: .empty, meter: &meter)
        var rewriter = Rewriter(plan: compiled.plan, removing: removing)
        let raw = try rewriter.rewrite(compiled.plan.root, at: [], meter: &meter)
        if rewriter.hasOptional, let refusal = rewriter.refusal { throw refusal }
        original = schema; originalPlan = compiled
        changes = rewriter.changes; absent = rewriter.absent
        if rewriter.changes.isEmpty {
            document = schema; strictPlan = compiled
        } else {
            try meter.resetValueBounds()
            document = try JSONSchemaDocument(raw, retrievalURI: schema.retrievalURI, meter: &meter)
            strictPlan = try compiler.compile(document, registry: .empty, meter: &meter)
        }
    }

    /// Turns a completed answer to ``document`` into a value of ``original``.
    ///
    /// A `null` that stands for an absent property is removed. Every other `null` stays. Where
    /// `anyOf` offers several schemas, the first one that accepts the value decides.
    /// - Parameters:
    ///   - value: The complete parsed answer.
    ///   - limits: Finite inclusive limits for the complete operation.
    /// - Returns: The value without placeholders, valid against ``original``.
    /// - Throws: ``JSONStrictSchemaFailure`` with reason `invalidValue` if the answer does not
    ///   satisfy ``document``, a resource failure, or cancellation.
    public func restore(_ value: JSON, limits: JSONLimits = .balanced) throws -> JSON {
        var meter = try JSONWorkMeter(limits: limits, domain: .schemaEvaluation)
        try JSONAdmission.value(value, meter: &meter)
        guard try strictPlan.plan.accepts(value, at: strictPlan.plan.root, meter: &meter) else {
            throw JSONStrictSchemaFailure(.invalidValue)
        }
        guard !absent.isEmpty else { return value }
        let result = try restore(value, originalPlan.plan.root, strictPlan.plan.root, meter: &meter)
        // The refusals above make this hold; checking costs one evaluation and proves it.
        guard try originalPlan.plan.accepts(result, at: originalPlan.plan.root, meter: &meter) else {
            throw JSONStrictSchemaFailure(.invalidValue)
        }
        return result
    }

    /// Follows a value through both plans. The value satisfies `strict`.
    private func restore(_ value: JSON, _ node: Int, _ strict: Int, meter: inout JSONWorkMeter) throws -> JSON {
        try meter.checkpoint(); try meter.work()
        let source = originalPlan.plan.nodes[node], target = strictPlan.plan.nodes[strict]
        if let reference = source.references.first, let other = target.references.first {
            return try restore(value, reference.target, other.target, meter: &meter)
        }
        let branches = source.children.filter { $0.keyword == .anyOf }
        if !branches.isEmpty {
            for (branch, other) in zip(branches, target.children.filter { $0.keyword == .anyOf })
            where try strictPlan.plan.accepts(value, at: other.target, meter: &meter) {
                return try restore(value, branch.target, other.target, meter: &meter)
            }
            return value
        }
        switch value {
        case .array(let items):
            guard let item = source.children.first(where: { $0.keyword == .items }),
                  let other = target.children.first(where: { $0.keyword == .items }) else { return value }
            var result: [JSON] = []
            for element in items {
                try meter.retain(JSONLogicalWeights.arraySlot)
                result.append(try restore(element, item.target, other.target, meter: &meter))
            }
            return .array(result)
        case .object(let object):
            var members: [JSONMember] = []
            for member in object {
                guard let property = try source.property(member.key, meter: &meter),
                      let other = try target.property(member.key, meter: &meter) else {
                    try meter.retain(JSONLogicalWeights.member); members.append(member); continue
                }
                var strict = other
                if absent.contains(property) {
                    if member.value == .null { continue }
                    // The rewritten property is `anyOf` of the declared schema and `null`.
                    guard let declared = strictPlan.plan.nodes[other].children.first(where: { $0.keyword == .anyOf }) else { continue }
                    strict = declared.target
                }
                try meter.retain(JSONLogicalWeights.member)
                members.append(.init(member.key, value: try restore(member.value, property, strict, meter: &meter)))
            }
            return .object(try JSONObject.indexed(admitted: members, meter: &meter))
        default: return value
        }
    }
}

/// A refused rewrite, or an answer that does not satisfy the rewritten schema.
///
/// The failure never retains the value. Compile and resource failures and cancellation pass
/// through unchanged.
public struct JSONStrictSchemaFailure: Error, Hashable, Sendable, CustomStringConvertible {
    /// A stable machine-readable reason; unknown spellings stay representable.
    public struct Reason: RawRepresentable, Hashable, Sendable, CustomStringConvertible {
        /// The stable spelling of this value.
        public let rawValue: String
        /// Creates a value from its stable spelling.
        /// - Parameter rawValue: The stable spelling, such as a reason added by a later release.
        public init(rawValue: String) { self.rawValue = rawValue }
        /// The stable spelling.
        public var description: String { rawValue }
        /// The schema has optional properties and a declaration that the rewrite could alter.
        public static let unsupportedDeclaration = Self(rawValue: "unsupportedDeclaration")
        /// A reference leads to a schema other than the root or a root `$defs` entry.
        public static let unsupportedReference = Self(rawValue: "unsupportedReference")
        /// Only annotations whose name starts with `x-` can be removed.
        public static let invalidAnnotation = Self(rawValue: "invalidAnnotation")
        /// The answer does not satisfy the rewritten schema.
        public static let invalidValue = Self(rawValue: "invalidValue")
    }
    /// The stable failure reason.
    public let reason: Reason
    /// The schema location of the refused declaration; empty for the other reasons.
    public let location: [JSONLocationComponent]
    init(_ reason: Reason, location: [JSONLocationComponent] = []) { self.reason = reason; self.location = location }
    /// The reason followed by the location as an RFC 6901 pointer, if any.
    public var description: String {
        guard !location.isEmpty else { return reason.rawValue }
        var pointer = ""
        for component in location {
            switch component {
            case .key(let key):
                pointer += "/"
                for character in key.string.unicodeScalars {
                    switch character {
                    case "~": pointer += "~0"
                    case "/": pointer += "~1"
                    default: pointer.unicodeScalars.append(character)
                    }
                }
            case .index(let index): pointer += "/\(index)"
            }
        }
        return "\(reason.rawValue) at \(pointer)"
    }
}

private extension JSONSchemaPlan {
    func accepts(_ value: JSON, at node: Int, meter: inout JSONWorkMeter) throws -> Bool {
        // Only the verdict is needed, so rejected alternatives must not fill the issue budget.
        let options = JSONSchemaOptions(limits: meter.limits, output: .flag, diagnosticPolicy: .bestEffort)
        var evaluator = JSONSchemaEvaluation(plan: self, options: options)
        return try evaluator.evaluate(value, at: node, meter: &meter).isValid
    }
}

private extension JSONSchemaPlan.Node {
    func property(_ key: JSONKey, meter: inout JSONWorkMeter) throws -> Int? {
        for child in children where child.keyword == .properties {
            try meter.work()
            if child.token == key { return child.target }
        }
        return nil
    }
}

/// Builds the rewritten schema along the compiled plan, without following references.
private struct Rewriter {
    typealias Path = [JSONLocationComponent]
    typealias Keyword = JSONSchemaPlan.Keyword
    let plan: JSONSchemaPlan
    let removing: Set<String>
    var changes: [JSONStrictSchema.Change] = []
    var absent: Set<Int> = []
    var hasOptional = false
    /// The first declaration that would be refused; it only matters with an optional property.
    var refusal: JSONStrictSchemaFailure?

    /// Keywords whose verdict can depend on present members, or that `restore` does not follow.
    private static let refused: Set<Keyword> = [
        .allOf, .oneOf, .not, .if, .then, .else, .prefixItems, .contains, .patternProperties, .propertyNames,
        .dependentSchemas, .dependentRequired, .dependencies, .unevaluatedProperties, .unevaluatedItems,
        .minProperties, .maxProperties, .dynamicRef
    ]

    private mutating func refuse(_ reason: JSONStrictSchemaFailure.Reason, _ path: Path) {
        if refusal == nil { refusal = .init(reason, location: path) }
    }

    private mutating func record(_ kind: JSONStrictSchema.Change.Kind, _ path: Path, meter: inout JSONWorkMeter) throws {
        try meter.retain(32 * UInt64(path.count) + 32)
        changes.append(.init(kind: kind, path: path))
    }

    mutating func rewrite(_ index: Int, at path: Path, meter: inout JSONWorkMeter) throws -> JSON {
        try meter.checkpoint(); try meter.work(UInt64(path.count) + 1)
        let node = plan.nodes[index]
        guard let object = node.raw.objectValue else { return node.raw }
        try inspect(node, object, at: path, meter: &meter)

        let required = try object.lookup("required", meter: &meter)?.arrayValue ?? []
        var names = Set<JSONKey>()
        for value in required {
            try meter.work(); try meter.retain(32)
            if let name = value.stringValue { names.insert(JSONKey(name)) }
        }
        var added: [JSON] = []
        var members: [JSONMember] = []
        for member in object {
            try meter.work(); try meter.retain(JSONLogicalWeights.member)
            let key = member.key.string, field = path + [.key(member.key)]
            if removing.contains(key) {
                try record(.annotationRemoved, field, meter: &meter)
                continue
            }
            var value = member.value
            switch key {
            case "properties", "$defs":
                let keyword: Keyword = key == "properties" ? .properties : .defs
                guard value.objectValue != nil else { break }
                var entries: [JSONMember] = []
                for child in node.children where child.keyword == keyword {
                    guard let name = child.token else { continue }
                    try meter.work(); try meter.retain(JSONLogicalWeights.member)
                    let location = field + [.key(name)]
                    let isOptional = keyword == .properties && !names.contains(name)
                    var acceptsNull = false
                    if isOptional {
                        hasOptional = true; added.append(.string(name.string))
                        acceptsNull = try plan.accepts(.null, at: child.target, meter: &meter)
                        try record(acceptsNull ? .requiredNullable : .absentAsNull, location, meter: &meter)
                    }
                    var schema = try rewrite(child.target, at: location, meter: &meter)
                    if isOptional && !acceptsNull {
                        absent.insert(child.target)
                        try meter.retain(JSONLogicalWeights.member * 2 + JSONLogicalWeights.arraySlot * 2)
                        let null = try JSONObject.indexed(admitted: [.init("type", value: "null")], meter: &meter)
                        schema = .object(try JSONObject.indexed(admitted: [.init("anyOf", value: .array([schema, .object(null)]))], meter: &meter))
                    }
                    entries.append(.init(name, value: schema))
                }
                value = .object(try JSONObject.indexed(admitted: entries, meter: &meter))
            case "items":
                if let child = node.children.first(where: { $0.keyword == .items }) {
                    value = try rewrite(child.target, at: field, meter: &meter)
                }
            case "anyOf":
                var branches: [JSON] = []
                for (position, child) in node.children.filter({ $0.keyword == .anyOf }).enumerated() {
                    try meter.retain(JSONLogicalWeights.arraySlot)
                    branches.append(try rewrite(child.target, at: field + [.index(position)], meter: &meter))
                }
                value = .array(branches)
            default: break
            }
            members.append(.init(member.key, value: value))
        }
        if !added.isEmpty {
            // The declared names keep their place; the added ones follow in declaration order.
            let all = JSON.array(required + added)
            try meter.retain(JSONLogicalWeights.arraySlot * UInt64(required.count + added.count))
            if let position = members.firstIndex(where: { $0.key.string == "required" }) {
                members[position] = .init("required", value: all)
            } else {
                members.append(.init("required", value: all))
            }
        } else if try object.lookup("properties", meter: &meter)?.objectValue != nil,
                  try object.lookup("required", meter: &meter) == nil {
            // Tools without parameters look like this. An empty list changes no verdict.
            try meter.retain(JSONLogicalWeights.member)
            try record(.emptyRequiredAdded, path + [.key("required")], meter: &meter)
            members.append(.init("required", value: .array([])))
        }
        return .object(try JSONObject.indexed(admitted: members, meter: &meter))
    }

    private mutating func inspect(_ node: JSONSchemaPlan.Node, _ object: JSONObject, at path: Path,
                                  meter: inout JSONWorkMeter) throws {
        var shapes = Set<String>(), values: Path?
        for member in object {
            guard let keyword = try Keyword.classify(member.key, meter: &meter) else { continue }
            let field = path + [.key(member.key)]
            if Self.refused.contains(keyword) { refuse(.unsupportedDeclaration, field); continue }
            switch keyword {
            case .additionalProperties where member.value.objectValue != nil: refuse(.unsupportedDeclaration, field)
            case .properties, .required: shapes.insert("object")
            case .ref, .anyOf: shapes.insert(keyword.rawValue)
            case .items: shapes.insert("array")
            case .enum, .const: values = field
            default: break
            }
        }
        // `restore` follows one way per schema. A reference or union next to another shape, and
        // listed values next to any of them, could disagree about which members are present.
        if shapes.count > 1 && (shapes.contains("$ref") || shapes.contains("anyOf")) { refuse(.unsupportedDeclaration, path) }
        if !shapes.isEmpty, let values { refuse(.unsupportedDeclaration, values) }
        for reference in node.references {
            let target = plan.nodes[reference.target], tokens = target.pointer.tokens
            guard target.document == plan.nodes[plan.root].document,
                  tokens.isEmpty || tokens.count == 2 && tokens[0].string == "$defs" else {
                refuse(.unsupportedReference, path + [.key(JSONKey(reference.keyword.rawValue))]); continue
            }
        }
    }
}
