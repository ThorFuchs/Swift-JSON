// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONSchema

struct SwiftProperty {
    let key: String
    let name: String
    var type: SwiftType
    var isOptional: Bool
    var comments: [String]
}
struct SwiftDeclaration {
    enum Body {
        case structure([SwiftProperty])
        case enumeration([(name: String, value: String)])
        case alias(SwiftType)
    }
    let name: String
    var comments: [String]
    var body: Body
    var nested: [SwiftDeclaration] = []
}
indirect enum SwiftType {
    /// A standard, Foundation, Swift-JSON or nested type.
    case plain(String)
    /// A top-level type that a `$ref` points to.
    case reference(String)
    case array(SwiftType, optionalElements: Bool)
    case dictionary(SwiftType, optionalValues: Bool)

    var text: String {
        switch self {
        case .plain(let name), .reference(let name): name
        case .array(let element, let optional): "[" + element.text + (optional ? "?]" : "]")
        case .dictionary(let value, let optional): "[String: " + value.text + (optional ? "?]" : "]")
        }
    }
    static var json: SwiftType { .plain("JSON") }
}

/// Reads a compiled schema and decides on types and names.
struct SwiftModel {
    private enum Shape {
        case structure(JSONObject)
        case enumeration([String])
        case dictionary(JSON?)
        case array(JSON?, byPosition: Bool)
        case string(format: String?)
        case integer(JSONObject), number, boolean, null
        case reference(String)
        /// The schema only wraps this one.
        case same(JSON)
        /// Swift has no type for it.
        case json(String)
    }
    private struct Resolved { var type: SwiftType; var isOptional = false; var comments: [String] = [] }

    let root: JSON
    let options: JSONSwiftOptions
    /// Names of the types for `$ref` targets, by reference text.
    private var referenceNames: [String: String] = [:]
    private var topLevelNames: Set<String>
    private var pending: [(name: String, schema: JSON)] = []
    /// Deeper nesting has no use in Swift source. The model recurses once per level, and
    /// this many fit the 512 KB stacks of worker threads on Apple platforms in debug builds.
    private static let maximumNesting = 32

    init(root: JSON, options: JSONSwiftOptions) {
        self.root = root; self.options = options
        topLevelNames = SwiftNames.takenTypes.union([options.rootName])
        referenceNames["#"] = options.rootName
    }

    mutating func build(meter: inout JSONWorkMeter) throws -> [SwiftDeclaration] {
        // Names of reference targets are reserved first, so nested types never hide them.
        try reserveReferences(meter: &meter)
        var declarations: [SwiftDeclaration] = []
        var nested: [SwiftDeclaration] = []
        if let named = try declaration(of: root, name: options.rootName, enclosing: [], depth: 0, meter: &meter) {
            declarations.append(named)
        } else {
            var used = topLevelNames
            let resolved = try resolve(root, name: options.rootName, used: &used, enclosing: [], nested: &nested, inlined: [], depth: 0, meter: &meter)
            let type = resolved.isOptional ? SwiftType.plain(resolved.type.text + "?") : resolved.type
            declarations.append(SwiftDeclaration(name: options.rootName, comments: try description(of: root, meter: &meter) + resolved.comments, body: .alias(type)))
            declarations += nested
            topLevelNames = used
        }
        while !pending.isEmpty {
            let (name, schema) = pending.removeFirst()
            if let next = try declaration(of: schema, name: name, enclosing: [], depth: 0, meter: &meter) { declarations.append(next) }
        }
        try breakCycles(&declarations, meter: &meter)
        return declarations
    }

    // MARK: Reading keywords

    private func object(_ schema: JSON) -> JSONObject { schema.objectValue ?? JSONObject(empty: ()) }
    private func description(of schema: JSON, meter: inout JSONWorkMeter) throws -> [String] {
        guard let text = object(schema)["description"]?.stringValue else { return [] }
        try meter.work(UInt64(text.utf8.count)); try meter.retain(UInt64(text.utf8.count))
        return SwiftNames.commentLines(text)
    }
    /// The shape of a schema, and whether `null` is valid too.
    private func shape(of schema: JSON, meter: inout JSONWorkMeter) throws -> (shape: Shape, isNullable: Bool) {
        try meter.work(8)
        guard case .object(let object) = schema else { return (.json("the schema accepts any value"), false) }
        let combined = ["$ref", "$dynamicRef", "anyOf", "oneOf", "allOf"].filter { object[$0] != nil }
        let structural = ["type", "enum", "const", "properties", "patternProperties", "additionalProperties", "items", "prefixItems", "if", "not"].filter { object[$0] != nil }
        if !combined.isEmpty, object["properties"] == nil {
            // `type` next to a combination repeats what the combination says.
            guard combined.count == 1, structural.allSatisfy({ $0 == "type" }) else { return (.json("the schema combines \((combined + structural).joined(separator: ", "))"), false) }
            if let reference = object["$ref"]?.stringValue { return (.reference(reference), false) }
            guard let choices = object[combined[0]]?.arrayValue else { return (.json("the schema uses \(combined[0])"), false) }
            try meter.work(UInt64(choices.count))
            if combined[0] == "allOf" {
                return choices.count == 1 ? (.same(choices[0]), false) : (.json("the schema combines several schemas with allOf"), false)
            }
            let values = choices.filter { $0.objectValue?["type"] != "null" }
            guard values.count == 1 else { return (.json("the schema allows several alternatives"), false) }
            return (.same(values[0]), values.count < choices.count)
        }
        var kinds: [String] = switch object["type"] {
        case .string(let kind): [kind]
        case .array(let kinds): kinds.compactMap(\.stringValue)
        default: []
        }
        var isNullable = kinds.contains("null")
        if let values = object["enum"]?.arrayValue ?? object["const"].map({ [$0] }) {
            try meter.work(UInt64(values.count))
            let strings = values.compactMap(\.stringValue)
            isNullable = values.contains(.null) && (kinds.isEmpty || isNullable)
            if !strings.isEmpty, strings.count + (values.contains(.null) ? 1 : 0) == values.count {
                // Swift compares strings by canonical equivalence, JSON by scalars.
                return Set(strings).count == strings.count ? (.enumeration(strings), isNullable) : (.string(format: nil), isNullable)
            }
            if kinds.isEmpty { return (.json("the schema lists values of several kinds"), false) }
        }
        if kinds == ["null"] { return (.null, true) }
        kinds.removeAll { $0 == "null" }
        if kinds.contains("number") { kinds.removeAll { $0 == "integer" } }
        if kinds.isEmpty {
            if object["properties"] != nil { kinds = ["object"] }
            else if object["items"] != nil || object["prefixItems"] != nil { kinds = ["array"] }
            else { return (.json("the schema names no type"), false) }
        }
        guard kinds.count == 1 else { return (.json("the schema allows \(kinds.joined(separator: ", "))"), false) }
        switch kinds[0] {
        case "object":
            guard let properties = object["properties"]?.objectValue, !properties.isEmpty else {
                let values = object["patternProperties"] == nil ? object["additionalProperties"] : nil
                return (.dictionary(values?.objectValue == nil ? nil : values), isNullable)
            }
            try meter.work(UInt64(properties.count))
            guard Set(properties.map(\.key.string)).count == properties.count else { return (.json("two member names differ only in their Unicode form"), false) }
            return (.structure(object), isNullable)
        case "array": return (.array(object["items"], byPosition: object["prefixItems"] != nil), isNullable)
        case "string": return (.string(format: object["format"]?.stringValue), isNullable)
        case "integer": return (.integer(object), isNullable)
        case "number": return (.number, isNullable)
        default: return (.boolean, isNullable)
        }
    }

    // MARK: References

    private mutating func reserveReferences(meter: inout JSONWorkMeter) throws {
        for keyword in ["$defs", "definitions"] {
            guard let definitions = object(root)[keyword]?.objectValue else { continue }
            for member in definitions {
                try meter.work(UInt64(member.key.string.utf8.count) + 1); try meter.retain(JSONLogicalWeights.member)
                let pointer = try "#" + JSONPointer(tokens: [keyword, member.key.string]).encodedString(meter: &meter)
                referenceNames[pointer] = makeTopLevelName(SwiftNames.type(member.key.string))
            }
        }
        // References into other places, such as `#/properties/address`.
        var stack = [root]
        while let value = stack.popLast() {
            try meter.work()
            switch value {
            case .array(let elements): stack += elements.reversed()
            case .object(let object):
                if let reference = object["$ref"]?.stringValue, referenceNames[reference] == nil {
                    try meter.work(UInt64(reference.utf8.count)); try meter.retain(JSONLogicalWeights.member)
                    referenceNames[reference] = makeTopLevelName(SwiftNames.type(String(reference.split(separator: "/").last ?? "")))
                }
                stack += object.reversed().map(\.value)
            default: break
            }
        }
    }
    private mutating func makeTopLevelName(_ name: String) -> String {
        SwiftNames.unique(SwiftNames.takenTypes.contains(name) ? name + "Value" : name, in: &topLevelNames)
    }
    /// The schema a local reference points to; nil for anchors and embedded resources.
    private func target(of reference: String, meter: inout JSONWorkMeter) throws -> JSON? {
        if reference == "#" { return root }
        guard reference.hasPrefix("#/"), !reference.utf8.contains(37) else { return nil }
        let pointer = try JSONPointer.parse(String(reference.dropFirst()), meter: &meter)
        return try pointer.resolveIfPresent(in: root, meter: &meter)
    }

    // MARK: Types

    /// A struct or an enum for the schema, or nil when it needs no declaration of its own.
    private mutating func declaration(of schema: JSON, name: String, enclosing: Set<String>, depth: Int, meter: inout JSONWorkMeter) throws -> SwiftDeclaration? {
        try meter.retain(JSONLogicalWeights.node + UInt64(name.utf8.count))
        let comments = try description(of: schema, meter: &meter)
        switch try shape(of: schema, meter: &meter).shape {
        case .enumeration(let values):
            var used: Set<String> = [], cases: [(name: String, value: String)] = []
            for value in values {
                try meter.work(UInt64(value.utf8.count) + 1); try meter.retain(JSONLogicalWeights.member + 2 * UInt64(value.utf8.count))
                cases.append((SwiftNames.unique(SwiftNames.member(value), in: &used), value))
            }
            return SwiftDeclaration(name: name, comments: comments, body: .enumeration(cases))
        case .structure(let object):
            let required = Set(object["required"]?.arrayValue?.compactMap { $0.stringValue.map { JSONKey($0) } } ?? [])
            var names: Set<String> = [], nested: [SwiftDeclaration] = [], properties: [SwiftProperty] = []
            // A nested type may not hide a type that is in use further out.
            let enclosing = enclosing.union([name])
            var types = topLevelNames.union(enclosing)
            try meter.work(UInt64(types.count + required.count))
            for member in object["properties"]?.objectValue ?? JSONObject(empty: ()) {
                let key = member.key.string
                try meter.work(UInt64(key.utf8.count) + 1); try meter.retain(JSONLogicalWeights.member + 2 * UInt64(key.utf8.count))
                let resolved = try resolve(member.value, name: SwiftNames.type(key), used: &types, enclosing: enclosing, nested: &nested, inlined: [], depth: depth + 1, meter: &meter)
                properties.append(SwiftProperty(key: key, name: SwiftNames.unique(SwiftNames.member(key), in: &names), type: resolved.type,
                                                isOptional: resolved.isOptional || !required.contains(member.key),
                                                comments: try propertyComments(member.value, nested: nested, type: resolved.type, meter: &meter) + resolved.comments))
            }
            var notes = comments
            if ["allOf", "anyOf", "oneOf", "$ref", "$dynamicRef", "if"].contains(where: { object[$0] != nil }) { notes.append("The schema has further rules that this type does not express.") }
            if object["additionalProperties"]?.objectValue != nil || object["patternProperties"] != nil { notes.append("The schema describes further members, which decoding ignores.") }
            return SwiftDeclaration(name: name, comments: notes, body: .structure(properties), nested: nested)
        default: return nil
        }
    }
    /// A description next to the keywords of a declared type is written there, not here.
    private func propertyComments(_ schema: JSON, nested: [SwiftDeclaration], type: SwiftType, meter: inout JSONWorkMeter) throws -> [String] {
        let isWrapper = ["$ref", "anyOf", "oneOf", "allOf"].contains { object(schema)[$0] != nil }
        if !isWrapper, case .plain(let name) = type, nested.contains(where: { $0.name == name }) { return [] }
        return try description(of: schema, meter: &meter)
    }
    private mutating func resolve(_ schema: JSON, name: String, used: inout Set<String>, enclosing: Set<String>, nested: inout [SwiftDeclaration],
                                  inlined: Set<String>, depth: Int, meter: inout JSONWorkMeter) throws -> Resolved {
        guard depth < Self.maximumNesting else {
            return Resolved(type: .json, comments: ["Any JSON value: the schema nests deeper than \(Self.maximumNesting) levels."])
        }
        let (shape, isNullable) = try shape(of: schema, meter: &meter)
        var result: Resolved
        switch shape {
        case .json(let reason): return Resolved(type: .json, comments: ["Any JSON value: \(reason)."])
        case .null: return Resolved(type: .json, isOptional: true, comments: ["The schema only allows null."])
        case .boolean: result = Resolved(type: .plain("Bool"))
        case .integer(let object): result = Resolved(type: try integer(object, meter: &meter))
        case .number: result = Resolved(type: decimal)
        case .string(let format):
            switch format {
            case "date-time" where options.usesFormatTypes: result = Resolved(type: .plain("Date"))
            case "uuid" where options.usesFormatTypes: result = Resolved(type: .plain("UUID"))
            case "uri" where options.usesFormatTypes: result = Resolved(type: .plain("URL"))
            default: result = Resolved(type: .plain("String"))
            }
        case .structure, .enumeration:
            let free = SwiftNames.unique(SwiftNames.takenTypes.contains(name) ? name + "Value" : name, in: &used)
            guard let new = try declaration(of: schema, name: free, enclosing: enclosing, depth: depth, meter: &meter) else { throw JSONFailure(.configuration, code: .invalidOperation) }
            nested.append(new)
            result = Resolved(type: .plain(free))
        case .array(let items, let byPosition):
            guard !byPosition else { result = Resolved(type: .array(.json, optionalElements: false), comments: ["The schema describes each element by its position."]); break }
            guard let items, items != true, items != false else { result = Resolved(type: .array(.json, optionalElements: false)); break }
            let element = try resolve(items, name: SwiftNames.element(of: name), used: &used, enclosing: enclosing, nested: &nested, inlined: inlined, depth: depth + 1, meter: &meter)
            result = Resolved(type: .array(element.type, optionalElements: element.isOptional), comments: element.comments)
        case .dictionary(let values):
            guard let values else { result = Resolved(type: .dictionary(.json, optionalValues: false)); break }
            let value = try resolve(values, name: SwiftNames.element(of: name), used: &used, enclosing: enclosing, nested: &nested, inlined: inlined, depth: depth + 1, meter: &meter)
            result = Resolved(type: .dictionary(value.type, optionalValues: value.isOptional), comments: value.comments)
        case .same(let other):
            result = try resolve(other, name: name, used: &used, enclosing: enclosing, nested: &nested, inlined: inlined, depth: depth + 1, meter: &meter)
        case .reference(let reference):
            guard let target = try target(of: reference, meter: &meter) else {
                return Resolved(type: .json, comments: ["Any JSON value: the schema refers to \(SwiftNames.literal(reference)), which is not a JSON Pointer in this document."])
            }
            let (targetShape, targetNullable) = try self.shape(of: target, meter: &meter)
            switch targetShape {
            case .structure, .enumeration:
                result = Resolved(type: .reference(self.name(of: reference, target: target)), isOptional: targetNullable)
            default:
                // Other targets need no declaration and are written in place.
                guard !inlined.contains(reference) else { return Resolved(type: .json, comments: ["Any JSON value: the schema contains itself."]) }
                result = try resolve(target, name: name, used: &used, enclosing: enclosing, nested: &nested, inlined: inlined.union([reference]), depth: depth + 1, meter: &meter)
            }
        }
        if isNullable { result.isOptional = true }
        return result
    }
    /// The type name of a reference target; its declaration is queued when first used.
    private var declared: Set<String> = ["#"]
    private mutating func name(of reference: String, target: JSON) -> String {
        let name = referenceNames[reference] ?? makeTopLevelName(SwiftNames.type(String(reference.split(separator: "/").last ?? "")))
        referenceNames[reference] = name
        if declared.insert(reference).inserted { pending.append((name, target)) }
        return name
    }
    private var decimal: SwiftType {
        switch options.numbers { case .decimal: .plain("Decimal"); case .double: .plain("Double"); case .jsonNumber: .plain("JSONNumber") }
    }
    private func integer(_ object: JSONObject, meter: inout JSONWorkMeter) throws -> SwiftType {
        for bound in ["minimum", "maximum", "exclusiveMinimum", "exclusiveMaximum"] {
            guard let number = object[bound]?.numberValue, number.isInteger else { continue }
            let isAbove = try number.compare(to: JSONNumber(integer: Int64.max), meter: &meter) == .orderedDescending
            let isBelow = try number.compare(to: JSONNumber(integer: Int64.min), meter: &meter) == .orderedAscending
            if isAbove || isBelow { return options.numbers == .jsonNumber ? .plain("JSONNumber") : .plain("Decimal") }
        }
        return .plain("Int")
    }

    // MARK: Recursion

    /// A struct cannot contain itself. Arrays and dictionaries can hold the recursion;
    /// a direct member that closes a cycle becomes a `JSON` value.
    private func breakCycles(_ declarations: inout [SwiftDeclaration], meter: inout JSONWorkMeter) throws {
        var edges: [String: [String]] = [:]
        for declaration in declarations { edges[declaration.name] = try directReferences(declaration, meter: &meter) }
        func reaches(_ start: String, _ goal: String, meter: inout JSONWorkMeter) throws -> Bool {
            var seen: Set<String> = [start], stack = [start]
            while let name = stack.popLast() {
                if name == goal { return true }
                for next in edges[name] ?? [] { try meter.work(); if seen.insert(next).inserted { stack.append(next) } }
            }
            return false
        }
        func visit(_ declaration: inout SwiftDeclaration, top: String, meter: inout JSONWorkMeter) throws {
            if case .structure(var properties) = declaration.body {
                for index in properties.indices {
                    guard case .reference(let name) = properties[index].type, try reaches(name, top, meter: &meter) else { continue }
                    properties[index].type = .json
                    properties[index].comments.append("Any JSON value: a \(name) here would contain itself.")
                    if let edge = edges[top]?.firstIndex(of: name) { edges[top]?.remove(at: edge) }
                }
                declaration.body = .structure(properties)
            }
            for index in declaration.nested.indices { try visit(&declaration.nested[index], top: top, meter: &meter) }
        }
        for index in declarations.indices { let name = declarations[index].name; try visit(&declarations[index], top: name, meter: &meter) }
    }
    private func directReferences(_ declaration: SwiftDeclaration, meter: inout JSONWorkMeter) throws -> [String] {
        var result: [String] = []
        if case .structure(let properties) = declaration.body {
            try meter.work(UInt64(properties.count))
            for property in properties { if case .reference(let name) = property.type { result.append(name) } }
        }
        for nested in declaration.nested { result += try directReferences(nested, meter: &meter) }
        return result
    }
}
