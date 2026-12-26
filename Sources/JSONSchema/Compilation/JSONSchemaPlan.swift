// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONRegexRuntime

/// Package-private indexed graph. Evaluation never reparses a URI or exposes engine types.
package struct JSONSchemaPlan: Sendable {
    package enum Keyword: String, Sendable, CaseIterable {
        case id = "$id", schema = "$schema", ref = "$ref", dynamicRef = "$dynamicRef"
        case anchor = "$anchor", dynamicAnchor = "$dynamicAnchor", vocabulary = "$vocabulary", defs = "$defs", comment = "$comment"
        case allOf, anyOf, oneOf, not, `if`, then, `else`
        case prefixItems, items, contains, properties, patternProperties, additionalProperties, propertyNames, dependentSchemas
        case unevaluatedProperties, unevaluatedItems
        case type, `enum`, const, multipleOf, minimum, maximum, exclusiveMinimum, exclusiveMaximum
        case minLength, maxLength, pattern, format
        case minItems, maxItems, uniqueItems, minContains, maxContains, minProperties, maxProperties, required, dependentRequired
        case title, description, `default`, examples, deprecated, readOnly, writeOnly
        case contentEncoding, contentMediaType, contentSchema
        // Legacy containers remain non-applicative declarations, but referenced subschemas have locations.
        case definitions, dependencies
        /// One hash lookup instead of the synthesized raw-value search over every case.
        private static let byName = Dictionary(uniqueKeysWithValues: allCases.map { ($0.rawValue, $0) })
        private static let longestName = allCases.reduce(0) { Swift.max($0, $1.rawValue.utf8.count) }
        /// Keywords that `JSONSchemaAssertions.test` decides; every other keyword passes it.
        package var isAssertion: Bool {
            switch self {
            case .type, .const, .enum, .minimum, .maximum, .exclusiveMinimum, .exclusiveMaximum, .multipleOf,
                 .minLength, .maxLength, .minItems, .maxItems, .minProperties, .maxProperties, .required,
                 .dependentRequired, .uniqueItems: true
            default: false
            }
        }
        package static func classify(_ key: JSONKey, meter: inout JSONWorkMeter) throws -> Self? {
            // One bulk charge per key instead of one per byte. Longer keys and non-ASCII keys are
            // never keywords (the ASCII check keeps canonical equivalents such as U+212A out).
            let utf8 = key.string.utf8
            if !utf8.isEmpty { try meter.work(UInt64(utf8.count)) }
            guard utf8.count <= longestName else { return nil }
            for byte in utf8 where byte > 127 { return nil }
            return byName[key.string]
        }
    }
    package struct Child: Sendable { let keyword: Keyword; let token: JSONKey?; let target: Int }
    package struct Reference: Sendable { let keyword: Keyword; let target: Int; let dynamicAnchor: JSONKey? }
    package struct Pattern: Sendable { let keyword: Keyword; let key: JSONKey?; let program: RegexProgram }
    /// An assertion keyword of a node whose vocabulary applies, with its declaration, in member order.
    package struct Assertion: Sendable { let keyword: Keyword; let declaration: JSON }
    package struct Anchor: Sendable { let name: JSONKey; let node: Int; let dynamic: Bool }
    package struct Resource: Sendable { let uri: JSONSchemaURI; let root: Int; var anchors: [Anchor] = [] }
    package struct Node: Sendable {
        let raw: JSON
        let document: Int
        let pointer: JSONPointer
        var base: JSONSchemaURI
        var resource: Int
        var children: [Child] = []
        var references: [Reference] = []
        var patterns: [Pattern] = []
        var vocabulary: JSONSchemaVocabulary = .standard
        var metaSchema: Int?
        var formatAssertion: Bool = false
        /// A Draft 7 `$ref` object: its other members are ignored.
        var referenceOnly: Bool = false
        /// Filled once the vocabularies are final, so evaluation never reclassifies keys.
        var assertions: [Assertion] = []
    }
    package let documents: [JSONSchemaDocument]
    package let nodes: [Node]
    package let resources: [Resource]
    package let root: Int
    /// One program per node, at the same index.
    let programs: [JSONSchemaNodeProgram]
    /// Whether any node asks for unevaluated locations. Without one, evaluated locations have no reader.
    let tracksEvaluated: Bool

    init(documents: [JSONSchemaDocument], nodes: [Node], resources: [Resource], root: Int) {
        self.documents = documents; self.nodes = nodes; self.resources = resources; self.root = root
        programs = nodes.map(JSONSchemaNodeProgram.init)
        tracksEvaluated = programs.contains { !$0.steps.isDisjoint(with: [.unevaluatedProperties, .unevaluatedItems]) }
    }
}
