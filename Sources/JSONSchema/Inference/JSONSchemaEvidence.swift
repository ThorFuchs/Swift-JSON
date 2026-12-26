// SPDX-License-Identifier: Apache-2.0
import JSON

/// What has been seen so far, one node per place in the samples. Nodes form a tree in
/// one array and refer to each other by index, so neither the depth of a sample nor the
/// depth of the schema uses the call stack. Samples themselves are not retained.
package struct JSONSchemaEvidence {
    /// Kinds in the order `type` lists them.
    private struct Kinds: OptionSet {
        let rawValue: UInt8
        static let object = Kinds(rawValue: 1), array = Kinds(rawValue: 2), string = Kinds(rawValue: 4)
        static let integer = Kinds(rawValue: 8), number = Kinds(rawValue: 16), boolean = Kinds(rawValue: 32), null = Kinds(rawValue: 64)
        static let names: [(Kinds, String)] = [(.object, "object"), (.array, "array"), (.string, "string"), (.integer, "integer"),
                                               (.number, "number"), (.boolean, "boolean"), (.null, "null")]
    }
    private struct Property { let key: JSONKey; let node: Int; var present: UInt64 }
    /// How the elements of the arrays at one place are described.
    private enum Items {
        case none
        /// One node for all elements.
        case shared(Int)
        /// One node per position; every array so far had this length.
        case positions([Int])
        var nodes: [Int] { switch self { case .none: []; case .shared(let node): [node]; case .positions(let nodes): nodes } }
    }
    private struct Node {
        var kinds: Kinds = []
        var objects: UInt64 = 0
        var properties: [Property] = []
        var propertyIndex = JSONExactKeyIndex()
        var items = Items.none
        var sawEmptyArray = false
        var strings: UInt64 = 0
        /// The different strings in order of appearance; nil once there are too many.
        var distinct: [JSONKey]?
        var distinctIndex = JSONExactKeyIndex()
        /// The formats that every string so far has.
        var formats: [JSONSchemaFormats.Name]
        var minimum: JSONNumber?, maximum: JSONNumber?
        var examples: [JSON] = []
    }
    /// Logical bytes of an empty node.
    private static let nodeWeight: UInt64 = 256
    /// In order of preference; a string has at most one of them.
    private static let formats: [JSONSchemaFormats.Name] = [.dateTime, .date, .uuid, .uri, .email]

    private let options: JSONSchemaInferenceOptions
    private var nodes: [Node] = []
    private let root = 0

    package init(options: JSONSchemaInferenceOptions, meter: inout JSONWorkMeter) throws {
        guard options.enumLimit >= 0, options.exampleLimit >= 0, options.tupleLimit >= 0 else {
            throw JSONFailure(.configuration, code: .invalidLimits)
        }
        self.options = options
        _ = try makeNode(meter: &meter)
    }
    private mutating func makeNode(meter: inout JSONWorkMeter) throws -> Int {
        try meter.retain(Self.nodeWeight)
        nodes.append(Node(distinct: options.enumLimit > 0 ? [] : nil, formats: options.detectsFormats ? Self.formats : []))
        return nodes.count - 1
    }

    // MARK: Observing

    /// Checks a sample against the value limits, then observes it.
    package mutating func admit(_ sample: JSON, meter: inout JSONWorkMeter) throws {
        try meter.resetValueBounds()
        try JSONAdmission.value(sample, meter: &meter)
        try observe(sample, meter: &meter)
    }
    /// Observes a sample that the caller's ledger has already admitted.
    package mutating func observe(_ sample: JSON, meter: inout JSONWorkMeter) throws {
        try meter.retain(JSONLogicalWeights.frame)
        var stack = [(value: sample, node: root)]
        while let (value, node) = stack.popLast() {
            try meter.release(JSONLogicalWeights.frame)
            try meter.work()
            let first = stack.count
            switch value {
            case .null: nodes[node].kinds.insert(.null)
            case .boolean: nodes[node].kinds.insert(.boolean)
            case .number(let number): try observe(number, at: node, meter: &meter)
            case .string(let text): try observe(text, at: node, meter: &meter)
            case .object(let object):
                nodes[node].kinds.insert(.object)
                nodes[node].objects += 1
                for ordinal in object.indices {
                    let member = object[ordinal]
                    let property = try self.property(member.key, expectedAt: ordinal, of: node, meter: &meter)
                    nodes[node].properties[property].present += 1
                    try meter.retain(JSONLogicalWeights.frame)
                    stack.append((member.value, nodes[node].properties[property].node))
                }
            case .array(let array):
                nodes[node].kinds.insert(.array)
                try prepareItems(of: node, count: array.count, meter: &meter)
                switch nodes[node].items {
                case .none: break
                case .shared(let items):
                    for element in array { try meter.retain(JSONLogicalWeights.frame); stack.append((element, items)) }
                case .positions(let positions):
                    for (element, items) in zip(array, positions) { try meter.retain(JSONLogicalWeights.frame); stack.append((element, items)) }
                }
            }
            // Document order, so that members, enum values and examples appear as in the data.
            if stack.count - first > 1 {
                try meter.work(UInt64(stack.count - first))
                stack[first...].reverse()
            }
        }
    }
    /// Finds or adds a property. Records usually repeat their members in the same order,
    /// so the ordinal is tried before the index.
    private mutating func property(_ key: JSONKey, expectedAt ordinal: Int, of node: Int, meter: inout JSONWorkMeter) throws -> Int {
        if ordinal < nodes[node].properties.count {
            try meter.work()
            let expected = nodes[node].properties[ordinal].key
            if expected.fingerprint == key.fingerprint, try JSONComparison.textEquals(expected.string, key.string, meter: &meter) { return ordinal }
        }
        if let found = try nodes[node].propertyIndex.find(key, meter: &meter) { return found }
        let child = try makeNode(meter: &meter)
        try add(Property(key: key, node: child, present: 0), to: node, meter: &meter)
        return nodes[node].properties.count - 1
    }
    /// Adds a property whose key the node does not have.
    private mutating func add(_ property: Property, to node: Int, meter: inout JSONWorkMeter) throws {
        try meter.retain(JSONLogicalWeights.member + UInt64(property.key.string.utf8.count))
        try nodes[node].propertyIndex.insertAbsent(property.key, position: nodes[node].properties.count, meter: &meter)
        nodes[node].properties.append(property)
    }
    /// Chooses where the elements of an array with `count` elements belong.
    private mutating func prepareItems(of node: Int, count: Int, meter: inout JSONWorkMeter) throws {
        switch nodes[node].items {
        case .shared: return
        case .positions(let positions):
            guard positions.count != count, let target = positions.first else { return }
            nodes[node].items = .shared(target)
            try merge(positions.dropFirst().map { ($0, target) }, meter: &meter)
        case .none:
            // An array seen before without items was empty, so lengths already differ.
            let isFirst = !nodes[node].sawEmptyArray
            if count == 0 { nodes[node].sawEmptyArray = true; return }
            if isFirst, count <= options.tupleLimit {
                try meter.retain(UInt64(count) * JSONLogicalWeights.arraySlot)
                var positions: [Int] = []
                for _ in 0..<count { positions.append(try makeNode(meter: &meter)) }
                nodes[node].items = .positions(positions)
            } else {
                nodes[node].items = .shared(try makeNode(meter: &meter))
            }
        }
    }
    private mutating func observe(_ number: JSONNumber, at node: Int, meter: inout JSONWorkMeter) throws {
        nodes[node].kinds.insert(number.isInteger && !number.isFloatingPoint ? .integer : .number)
        if options.includesBounds { try widen(node, to: number, meter: &meter) }
        try addExample(.number(number), to: node, meter: &meter)
    }
    private mutating func widen(_ node: Int, to number: JSONNumber, meter: inout JSONWorkMeter) throws {
        let isLower = if let minimum = nodes[node].minimum { try number.compare(to: minimum, meter: &meter) == .orderedAscending } else { true }
        let isUpper = if let maximum = nodes[node].maximum { try number.compare(to: maximum, meter: &meter) == .orderedDescending } else { true }
        if isLower { try replace(\.minimum, of: node, with: number, meter: &meter) }
        if isUpper { try replace(\.maximum, of: node, with: number, meter: &meter) }
    }
    private mutating func replace(_ bound: WritableKeyPath<Node, JSONNumber?>, of node: Int, with number: JSONNumber, meter: inout JSONWorkMeter) throws {
        try meter.retain(Self.weight(number))
        if let old = nodes[node][keyPath: bound] { try meter.release(Self.weight(old)) }
        nodes[node][keyPath: bound] = number
    }
    private static func weight(_ number: JSONNumber) -> UInt64 {
        JSONLogicalWeights.node + UInt64(number.coefficientDigitCount) + UInt64(number.originalLexeme?.utf8.count ?? 0)
    }
    private mutating func observe(_ text: String, at node: Int, meter: inout JSONWorkMeter) throws {
        nodes[node].kinds.insert(.string)
        nodes[node].strings += 1
        if !nodes[node].formats.isEmpty { nodes[node].formats = try Self.formats(of: text, among: nodes[node].formats, meter: &meter) }
        if nodes[node].distinct != nil { try addDistinct(JSONKey(text, meter: &meter), to: node, meter: &meter) }
        try addExample(.string(text), to: node, meter: &meter)
    }
    /// The schema's own format recognizers decide; cheap checks before them only skip
    /// strings that cannot match, and URIs without `://`.
    private static func formats(of text: String, among candidates: [JSONSchemaFormats.Name], meter: inout JSONWorkMeter) throws -> [JSONSchemaFormats.Name] {
        try candidates.filter { name in
            try meter.work()
            let count = text.utf8.count
            switch name {
            case .date: guard count == 10 else { return false }
            case .dateTime: guard count >= 20, let byte = text.utf8.first, (48...57).contains(byte) else { return false }
            case .uuid: guard count == 36 else { return false }
            case .uri:
                try meter.work(UInt64(count))
                guard text.utf8.firstRange(of: "://".utf8) != nil else { return false }
            default:
                try meter.work(UInt64(count))
                guard text.utf8.contains(64) else { return false }
            }
            return try JSONSchemaFormats.test(text, name: name, meter: &meter)
        }
    }
    private mutating func addDistinct(_ text: JSONKey, to node: Int, meter: inout JSONWorkMeter) throws {
        guard let count = nodes[node].distinct?.count, try nodes[node].distinctIndex.find(text, meter: &meter) == nil else { return }
        guard count < options.enumLimit else { return try dropDistinct(of: node, meter: &meter) }
        try meter.retain(Self.weight(text))
        try nodes[node].distinctIndex.insertAbsent(text, position: count, meter: &meter)
        nodes[node].distinct?.append(text)
    }
    private mutating func dropDistinct(of node: Int, meter: inout JSONWorkMeter) throws {
        var bytes = nodes[node].distinctIndex.retainedBytes
        for text in nodes[node].distinct ?? [] { try meter.work(); bytes += Self.weight(text) }
        nodes[node].distinct = nil; nodes[node].distinctIndex = JSONExactKeyIndex()
        try meter.release(bytes)
    }
    private static func weight(_ text: JSONKey) -> UInt64 { JSONLogicalWeights.arraySlot + UInt64(text.string.utf8.count) }
    private mutating func addExample(_ value: JSON, to node: Int, meter: inout JSONWorkMeter) throws {
        guard nodes[node].examples.count < options.exampleLimit else { return }
        for example in nodes[node].examples where try JSONComparison.equals(example, value, meter: &meter) { return }
        let bytes: UInt64 = switch value {
        case .number(let number): Self.weight(number)
        case .string(let text): JSONLogicalWeights.node + UInt64(text.utf8.count)
        default: JSONLogicalWeights.node
        }
        try meter.retain(JSONLogicalWeights.arraySlot + bytes)
        nodes[node].examples.append(value)
    }

    // MARK: Merging

    /// Moves everything known about each source into its target. A source is not used again;
    /// each node is merged at most once, so the work stays proportional to the nodes made.
    private mutating func merge(_ pairs: [(source: Int, target: Int)], meter: inout JSONWorkMeter) throws {
        var pending = Array(pairs.reversed())
        try meter.retain(UInt64(pending.count) * JSONLogicalWeights.frame)
        while let (source, target) = pending.popLast() {
            try meter.release(JSONLogicalWeights.frame); try meter.work()
            let old = nodes[source]
            nodes[source] = Node(formats: [])
            var next: [(source: Int, target: Int)] = []
            nodes[target].kinds.formUnion(old.kinds)
            nodes[target].objects += old.objects
            for property in old.properties {
                if let found = try nodes[target].propertyIndex.find(property.key, meter: &meter) {
                    nodes[target].properties[found].present += property.present
                    next.append((property.node, nodes[target].properties[found].node))
                } else { try add(property, to: target, meter: &meter) }
            }
            next += combineItems(old, into: target)
            nodes[target].strings += old.strings
            if old.strings > 0 { nodes[target].formats.removeAll { !old.formats.contains($0) } }
            if let distinct = old.distinct {
                for text in distinct where nodes[target].distinct != nil { try addDistinct(text, to: target, meter: &meter) }
            } else if nodes[target].distinct != nil { try dropDistinct(of: target, meter: &meter) }
            for bound in [old.minimum, old.maximum] { if let bound { try widen(target, to: bound, meter: &meter) } }
            for example in old.examples { try addExample(example, to: target, meter: &meter) }
            try meter.retain(UInt64(next.count) * JSONLogicalWeights.frame)
            pending += next.reversed()
        }
    }
    /// Gives the target one description for the arrays of both nodes and returns the merges this needs.
    private mutating func combineItems(_ old: Node, into target: Int) -> [(source: Int, target: Int)] {
        let emptyArray = nodes[target].sawEmptyArray || old.sawEmptyArray
        nodes[target].sawEmptyArray = emptyArray
        if case .positions(let mine) = nodes[target].items, case .positions(let theirs) = old.items, mine.count == theirs.count {
            return Array(zip(theirs, mine))
        }
        // One side has no arrays at all: the other side's description stays valid.
        if !emptyArray {
            if case .none = old.items { return [] }
            if case .none = nodes[target].items { nodes[target].items = old.items; return [] }
        }
        let all = nodes[target].items.nodes + old.items.nodes
        guard let shared = all.first else { return [] }
        nodes[target].items = .shared(shared)
        return all.dropFirst().map { ($0, shared) }
    }

    // MARK: Writing the schema

    package func document(meter: inout JSONWorkMeter) throws -> JSONSchemaDocument {
        // Parents before children; built in reverse, every child exists before its parent.
        var order = [root], position = 0
        while position < order.count {
            try meter.work()
            let node = nodes[order[position]]; position += 1
            let children = node.properties.map(\.node) + node.items.nodes
            try meter.retain(UInt64(children.count) * JSONLogicalWeights.arraySlot)
            order += children
        }
        var schemas = [JSON?](repeating: nil, count: nodes.count)
        try meter.retain(UInt64(nodes.count) * JSONLogicalWeights.arraySlot)
        for index in order.reversed() {
            schemas[index] = try schema(of: nodes[index], isRoot: index == root, children: &schemas, meter: &meter)
        }
        try meter.resetValueBounds()
        return try JSONSchemaDocument(schemas[root] ?? .boolean(true), meter: &meter)
    }
    /// Takes the children it uses out of `children`.
    private func schema(of node: Node, isRoot: Bool, children: inout [JSON?], meter: inout JSONWorkMeter) throws -> JSON {
        var members: [JSONMember] = []
        func add(_ key: String, _ value: JSON, meter: inout JSONWorkMeter) throws {
            try meter.retain(JSONLogicalWeights.member)
            members.append(JSONMember(try JSONKey(key, meter: &meter), value: value))
        }
        func take(_ index: Int) -> JSON {
            defer { children[index] = nil }
            return children[index] ?? .boolean(true)
        }
        func array(_ values: [JSON], meter: inout JSONWorkMeter) throws -> JSON {
            try meter.work(UInt64(values.count)); try meter.retain(UInt64(values.count) * JSONLogicalWeights.arraySlot)
            return .array(values)
        }
        if isRoot { try add("$schema", "https://json-schema.org/draft/2020-12/schema", meter: &meter) }
        var kinds = node.kinds
        if kinds.contains(.number) { kinds.remove(.integer) } // Every integer is a number.
        let names = Kinds.names.filter { kinds.contains($0.0) }.map { JSON.string($0.1) }
        if names.count == 1 { try add("type", names[0], meter: &meter) } else if !names.isEmpty { try add("type", array(names, meter: &meter), meter: &meter) }

        let format = node.strings > 0 ? node.formats.first : nil
        var isEnum = false
        if let format { try add("format", .string(format.rawValue), meter: &meter) }
        else if let distinct = node.distinct, !distinct.isEmpty, kinds.subtracting(.null) == .string, node.strings >= 2 * UInt64(distinct.count) {
            isEnum = true
            try add("enum", array(distinct.map { .string($0.string) } + (kinds.contains(.null) ? [.null] : []), meter: &meter), meter: &meter)
        }
        if let minimum = node.minimum { try add("minimum", .number(minimum), meter: &meter) }
        if let maximum = node.maximum { try add("maximum", .number(maximum), meter: &meter) }

        if !node.properties.isEmpty {
            var properties: [JSONMember] = [], required: [JSON] = []
            for property in node.properties {
                try meter.work(); try meter.retain(JSONLogicalWeights.member)
                properties.append(JSONMember(property.key, value: take(property.node)))
                if property.present == node.objects { required.append(.string(property.key.string)) }
            }
            try add("properties", .object(JSONObject.indexed(admitted: properties, meter: &meter)), meter: &meter)
            if !required.isEmpty { try add("required", array(required, meter: &meter), meter: &meter) }
        }
        if options.closesObjects, kinds.contains(.object) { try add("additionalProperties", false, meter: &meter) }
        switch node.items {
        case .none: break
        case .shared(let items): try add("items", take(items), meter: &meter)
        case .positions(let positions):
            try add("prefixItems", array(positions.map { take($0) }, meter: &meter), meter: &meter)
            try add("items", false, meter: &meter)
            try add("minItems", .number(JSONNumber(integer: positions.count)), meter: &meter)
        }
        if !isEnum, !node.examples.isEmpty { try add("examples", array(node.examples, meter: &meter), meter: &meter) }
        return .object(try JSONObject.indexed(admitted: members, meter: &meter))
    }
}
