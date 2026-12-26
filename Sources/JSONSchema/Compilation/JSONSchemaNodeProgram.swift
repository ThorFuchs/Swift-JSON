// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONRegexRuntime

/// What evaluation needs to know about one plan node, derived once from its final declarations.
///
/// Every validated value consults its node, so this is a shared immutable object: reading it costs one
/// reference count instead of a copy of the whole node.
package final class JSONSchemaNodeProgram: Sendable {
    /// The applicator groups of a node, in evaluation order.
    package struct Steps: OptionSet, Sendable {
        package let rawValue: UInt32
        package init(rawValue: UInt32) { self.rawValue = rawValue }
        static let references = Self(rawValue: 1 << 0)
        static let allOf = Self(rawValue: 1 << 1)
        static let anyOf = Self(rawValue: 1 << 2)
        static let oneOf = Self(rawValue: 1 << 3)
        static let not = Self(rawValue: 1 << 4)
        static let condition = Self(rawValue: 1 << 5)
        static let properties = Self(rawValue: 1 << 6)
        static let patterns = Self(rawValue: 1 << 7)
        static let additionalProperties = Self(rawValue: 1 << 8)
        static let propertyNames = Self(rawValue: 1 << 9)
        static let dependentSchemas = Self(rawValue: 1 << 10)
        static let prefixItems = Self(rawValue: 1 << 11)
        static let items = Self(rawValue: 1 << 12)
        static let contains = Self(rawValue: 1 << 13)
        static let unevaluatedProperties = Self(rawValue: 1 << 14)
        static let unevaluatedItems = Self(rawValue: 1 << 15)
        static let object: Self = [.properties, .patterns, .additionalProperties, .propertyNames, .dependentSchemas, .unevaluatedProperties]
        static let array: Self = [.prefixItems, .items, .contains, .unevaluatedItems]
    }
    let resource: Int
    let boolean: Bool?
    let assertions: [JSONSchemaPlan.Assertion]
    /// The programs of `pattern`; `patternProperties` stays with the node.
    let patterns: [RegexProgram]
    /// The declared `format`, whatever its vocabulary; the options decide whether it asserts.
    let format: String?
    let formatAssertion: Bool
    let steps: Steps
    let children: [JSONSchemaPlan.Child]
    /// The declaration of `properties`. Its members and the children in `propertyChildren` have the same order.
    let properties: JSONObject?
    let propertyChildren: Range<Int>
    let prefixChildren: Range<Int>
    /// Whether the schema entries of `dependencies` apply like `dependentSchemas`.
    let appliesDependencies: Bool

    /// A node that only asserts: nothing it references, contains or applies needs an evaluation frame.
    var isLeaf: Bool { steps.isEmpty }

    init(_ node: JSONSchemaPlan.Node) {
        resource = node.resource; boolean = node.raw.booleanValue; assertions = node.assertions; children = node.children
        patterns = node.patterns.filter { $0.keyword == .pattern }.map(\.program)
        let raw = node.raw.objectValue
        format = node.referenceOnly ? nil : raw?["format"]?.stringValue
        formatAssertion = node.formatAssertion
        // The members of one keyword are compiled together, so its children are contiguous.
        func range(_ keyword: JSONSchemaPlan.Keyword) -> Range<Int> {
            guard let first = node.children.firstIndex(where: { $0.keyword == keyword }),
                  let last = node.children.lastIndex(where: { $0.keyword == keyword }) else { return 0..<0 }
            return first..<(last + 1)
        }
        propertyChildren = range(.properties); prefixChildren = range(.prefixItems)
        appliesDependencies = node.vocabulary.contains(.dependencies) && !node.referenceOnly
        properties = propertyChildren.isEmpty ? nil : raw?["properties"]?.objectValue
        var steps: Steps = node.references.isEmpty ? [] : .references
        for child in node.children {
            switch child.keyword {
            case .allOf: steps.insert(.allOf)
            case .anyOf: steps.insert(.anyOf)
            case .oneOf: steps.insert(.oneOf)
            case .not: steps.insert(.not)
            case .if: steps.insert(.condition)
            case .properties: steps.insert(.properties)
            case .patternProperties: steps.insert(.patterns)
            case .additionalProperties: steps.insert(.additionalProperties)
            case .propertyNames: steps.insert(.propertyNames)
            case .dependentSchemas: steps.insert(.dependentSchemas)
            case .dependencies: if appliesDependencies { steps.insert(.dependentSchemas) }
            case .prefixItems: steps.insert(.prefixItems)
            case .items: steps.insert(.items)
            case .contains: steps.insert(.contains)
            case .unevaluatedProperties: steps.insert(.unevaluatedProperties)
            case .unevaluatedItems: steps.insert(.unevaluatedItems)
            default: break
            }
        }
        self.steps = steps
    }
    /// The only child of a keyword that takes one schema.
    func child(_ keyword: JSONSchemaPlan.Keyword) -> JSONSchemaPlan.Child? { children.first { $0.keyword == keyword } }
}
