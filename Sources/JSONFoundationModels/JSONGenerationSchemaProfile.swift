// SPDX-License-Identifier: Apache-2.0
import JSON

/// The JSON Schema subset that Foundation Models guided generation accepts.
///
/// Compiling a schema with JSONSchema proves that it is valid Draft 2020-12; this
/// profile additionally proves that every declaration has a generation meaning, so
/// nothing is silently dropped when the framework builds its `GenerationSchema`.
///
/// The profile (version 1) admits:
/// - a root of `"type": "object"`, with optional root-level `$defs`;
/// - the types `object`, `array`, `string`, `integer`, `number` and `boolean`;
/// - `title` and `description` (strings) on every schema;
/// - for objects: `properties` (at most 128, non-empty ASCII names), `required`
///   (unique existing names), `"additionalProperties": false` and an optional
///   `x-order` that lists every property once;
/// - for arrays: `items`, `minItems`, `maxItems`;
/// - for strings: `enum` with 1 to 128 string values;
/// - for integers and numbers: `minimum`, `maximum`;
/// - local `{"$ref": "#/$defs/Name"}` references to object definitions, without
///   cycles, where every definition is used.
///
/// Nesting is limited to 16 schema levels. Every check runs under the finite limits.
public enum JSONGenerationSchemaProfile {
    /// The maximum schema nesting depth, counting the root as 1.
    public static let maximumDepth = 16
    /// The maximum number of properties per object and of values per `enum`.
    public static let maximumMembers = 128

    /// Checks that a raw schema lies inside the generation profile.
    /// - Parameters:
    ///   - schema: The raw JSON Schema object.
    ///   - limits: Finite inclusive limits for the check.
    /// - Throws: ``JSONGenerationFailure`` naming the first offending declaration,
    ///   a resource failure, or cancellation.
    public static func check(_ schema: JSON, limits: JSONLimits = .balanced) throws {
        var meter = try JSONWorkMeter(limits: limits, domain: .schemaCompilation)
        try JSONAdmission.value(schema, meter: &meter)
        try check(schema, meter: &meter)
    }

    package static func check(_ schema: JSON, meter: inout JSONWorkMeter) throws {
        var walker = try ProfileWalker(schema, meter: &meter)
        try walker.node(schema, at: [], depth: 1, root: true, meter: &meter)
        try walker.requireAllDefinitionsUsed(meter: &meter)
        try meter.checkpoint()
    }
}

private typealias Path = [JSONLocationComponent]

private func failure(_ reason: JSONGenerationFailure.Reason, _ path: Path) -> JSONGenerationFailure {
    JSONGenerationFailure(reason, location: path)
}

private func appending(_ base: Path, _ key: String, meter: inout JSONWorkMeter) throws -> Path {
    try meter.require(.pointerTokens, UInt64(base.count) + 1)
    try meter.work(UInt64(base.count) + UInt64(key.utf8.count) + 1)
    try meter.retain(32 * (UInt64(base.count) + 1) + UInt64(key.utf8.count))
    var result = base
    result.append(.key(JSONKey(key)))
    return result
}

private func isASCII(_ text: String, meter: inout JSONWorkMeter) throws -> Bool {
    for byte in text.utf8 {
        try meter.work()
        if byte > 127 { return false }
    }
    return true
}

private func equals(_ text: String, _ literal: String, meter: inout JSONWorkMeter) throws -> Bool {
    try JSONComparison.textEquals(text, literal, meter: &meter)
}

private struct ProfileWalker {
    private static let types = ["object", "array", "string", "integer", "number", "boolean"]

    private let definitions: JSONObject?
    private var used: [Bool]
    private var active: [Bool]

    init(_ schema: JSON, meter: inout JSONWorkMeter) throws {
        let defsPath: Path = [.key(JSONKey("$defs"))]
        var table: JSONObject?
        if let root = schema.objectValue, let value = try root.lookup("$defs", meter: &meter) {
            guard let object = value.objectValue, !object.isEmpty,
                  object.count <= JSONGenerationSchemaProfile.maximumMembers else {
                throw failure(.unsupportedSchema, defsPath)
            }
            for member in object {
                try meter.work()
                guard !member.key.string.isEmpty else { throw failure(.invalidReference, defsPath) }
            }
            table = object
        }
        let count = table?.count ?? 0
        try meter.retain(64 + UInt64(count) * 2)
        definitions = table
        used = Array(repeating: false, count: count)
        active = Array(repeating: false, count: count)
    }

    func requireAllDefinitionsUsed(meter: inout JSONWorkMeter) throws {
        guard let definitions else { return }
        for index in definitions.indices {
            try meter.work()
            guard used[index] else {
                throw failure(.unusedDefinition,
                              try appending([.key(JSONKey("$defs"))], definitions[index].key.string, meter: &meter))
            }
        }
    }

    mutating func node(_ raw: JSON, at path: Path, depth: Int, root: Bool = false,
                       allowReference: Bool = true, meter: inout JSONWorkMeter) throws {
        try meter.checkpoint(); try meter.work(); try meter.retain(64)
        guard depth <= JSONGenerationSchemaProfile.maximumDepth, let object = raw.objectValue else {
            throw failure(.unsupportedSchema, path)
        }
        if let reference = try object.lookup("$ref", meter: &meter) {
            try follow(reference, in: object, at: path, depth: depth, root: root,
                       allowReference: allowReference, meter: &meter)
            return
        }
        let type = try keywords(object, at: path, depth: depth, root: root, meter: &meter)
        if type == "object" {
            try objectShape(object, at: path, depth: depth, meter: &meter)
        } else if type == "array" {
            guard let item = try object.lookup("items", meter: &meter) else { throw failure(.unsupportedSchema, path) }
            try node(item, at: try appending(path, "items", meter: &meter), depth: depth + 1, meter: &meter)
        }
    }

    private mutating func follow(_ reference: JSON, in object: JSONObject, at path: Path, depth: Int,
                                 root: Bool, allowReference: Bool, meter: inout JSONWorkMeter) throws {
        let field = try appending(path, "$ref", meter: &meter)
        guard !root, allowReference, object.count == 1, let fragment = reference.stringValue,
              let definitions else {
            throw failure(.invalidReference, field)
        }
        let pointer: JSONPointer
        do { pointer = try JSONPointer.uriFragment(fragment, meter: &meter) }
        catch let error as JSONFailure where error.category == .pointer { throw failure(.invalidReference, field) }
        guard pointer.tokens.count == 2, try equals(pointer.tokens[0].string, "$defs", meter: &meter) else {
            throw failure(.invalidReference, field)
        }
        var found: Int?
        for index in definitions.indices {
            try meter.work()
            if try equals(definitions[index].key.string, pointer.tokens[1].string, meter: &meter) {
                found = index; break
            }
        }
        guard let index = found else { throw failure(.invalidReference, field) }
        guard !active[index] else { throw failure(.cyclicReference, field) }
        let target = definitions[index].value
        guard let concrete = target.objectValue,
              let kind = try concrete.lookup("type", meter: &meter)?.stringValue,
              try equals(kind, "object", meter: &meter) else {
            throw failure(.invalidReference, field)
        }
        used[index] = true; active[index] = true
        // Report problems inside the definition at the referencing position.
        try node(target, at: path, depth: depth, allowReference: false, meter: &meter)
        active[index] = false
    }

    /// Checks every keyword of one schema and returns its type.
    private func keywords(_ object: JSONObject, at path: Path, depth: Int, root: Bool,
                          meter: inout JSONWorkMeter) throws -> String {
        guard let type = try object.lookup("type", meter: &meter)?.stringValue,
              try isASCII(type, meter: &meter), Self.types.contains(type),
              !root || type == "object" else {
            throw failure(.unsupportedSchema, path)
        }
        for member in object {
            try meter.work()
            let key = member.key.string
            let field = try appending(path, key, meter: &meter)
            guard try isASCII(key, meter: &meter) else { throw failure(.unsupportedSchema, field) }
            switch key {
            case "type": break
            case "$defs":
                guard root else { throw failure(.unsupportedSchema, field) }
            case "title", "description":
                guard member.value.stringValue != nil else { throw failure(.unsupportedSchema, field) }
            case "properties", "required", "additionalProperties", "x-order":
                guard type == "object" else { throw failure(.unsupportedSchema, field) }
            case "items":
                guard type == "array" else { throw failure(.unsupportedSchema, field) }
            case "minItems", "maxItems":
                guard type == "array", let count = member.value.numberValue, count.isInteger, !count.isNegative else {
                    throw failure(.unsupportedSchema, field)
                }
            case "enum":
                guard type == "string", let values = member.value.arrayValue, !values.isEmpty,
                      values.count <= JSONGenerationSchemaProfile.maximumMembers else {
                    throw failure(.unsupportedSchema, field)
                }
                for value in values {
                    try meter.work()
                    guard value.stringValue != nil else { throw failure(.unsupportedSchema, field) }
                }
            case "minimum", "maximum":
                guard type == "integer" || type == "number", member.value.numberValue != nil else {
                    throw failure(.unsupportedSchema, field)
                }
            default:
                throw failure(.unsupportedSchema, field)
            }
        }
        return type
    }

    private mutating func objectShape(_ object: JSONObject, at path: Path, depth: Int,
                                      meter: inout JSONWorkMeter) throws {
        guard let properties = try object.lookup("properties", meter: &meter)?.objectValue,
              properties.count <= JSONGenerationSchemaProfile.maximumMembers,
              let required = try object.lookup("required", meter: &meter)?.arrayValue,
              try object.lookup("additionalProperties", meter: &meter)?.booleanValue == false else {
            throw failure(.unsupportedSchema, path)
        }
        let propertiesPath = try appending(path, "properties", meter: &meter)
        for member in properties {
            let child = try appending(propertiesPath, member.key.string, meter: &meter)
            guard !member.key.string.isEmpty, try isASCII(member.key.string, meter: &meter) else {
                throw failure(.unsupportedSchema, child)
            }
            try node(member.value, at: child, depth: depth + 1, meter: &meter)
        }
        try names(required, properties: properties, at: try appending(path, "required", meter: &meter), meter: &meter)
        if let order = try object.lookup("x-order", meter: &meter) {
            let orderPath = try appending(path, "x-order", meter: &meter)
            guard let values = order.arrayValue, values.count == properties.count else {
                throw failure(.unsupportedSchema, orderPath)
            }
            try names(values, properties: properties, at: orderPath, meter: &meter)
        }
    }

    /// Requires unique names of existing properties.
    private func names(_ values: [JSON], properties: JSONObject, at path: Path, meter: inout JSONWorkMeter) throws {
        guard values.count <= properties.count else { throw failure(.unsupportedSchema, path) }
        for index in values.indices {
            try meter.work()
            guard let name = values[index].stringValue, try properties.lookup(name, meter: &meter) != nil else {
                throw failure(.unsupportedSchema, path)
            }
            for previous in values[..<index] {
                try meter.work()
                guard let other = previous.stringValue, try !equals(name, other, meter: &meter) else {
                    throw failure(.unsupportedSchema, path)
                }
            }
        }
    }
}
