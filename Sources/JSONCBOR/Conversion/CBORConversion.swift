// SPDX-License-Identifier: Apache-2.0
// Original implementation of the conversions of RFC 8949, section 6.
import JSON

extension CBOR {
    /// Converts a JSON value; every JSON value has a CBOR form.
    ///
    /// ```swift
    /// let item = try CBOR(JSON.parse(#"{"price": 0.1, "count": 3}"#))
    /// ```
    ///
    /// Converting the result back with `JSON(_:options:)` gives an equal value under the
    /// default options. A number's spelling is not kept: `2.0` becomes the integer 2.
    ///
    /// - Parameters:
    ///   - json: The JSON value.
    ///   - options: Limits and the forms numbers may take.
    /// - Throws: `JSONFailure` for a number that the options refuse, an exceeded limit or cancellation.
    public init(_ json: JSON, options: CBORFromJSONOptions = .init()) throws(JSONFailure) {
        self = try JSONFailure.typed {
            var meter = try JSONWorkMeter(limits: options.limits, domain: .cbor)
            try JSONAdmission.value(json, meter: &meter)
            let item = try CBOR.item(json, numbers: options.numbers, meter: &meter)
            try meter.checkpoint()
            return item
        }
    }
    /// Expects an admitted value, whose depth is within the limits.
    package static func item(_ json: JSON, numbers: CBORFromJSONOptions.NumberPolicy, meter: inout JSONWorkMeter) throws -> CBOR {
        try meter.work(); try meter.retain(JSONLogicalWeights.node)
        switch json {
        case .array(let values): return try array(values, numbers: numbers, meter: &meter)
        case .object(let object): return try map(object, numbers: numbers, meter: &meter)
        default: return try leaf(json, numbers: numbers, meter: &meter)
        }
    }
    private static func leaf(_ json: JSON, numbers: CBORFromJSONOptions.NumberPolicy, meter: inout JSONWorkMeter) throws -> CBOR {
        switch json {
        case .null: return .null
        case .boolean(let value): return .boolean(value)
        case .string(let value): return .text(value)
        case .number(let value): return try item(value, policy: numbers, meter: &meter)
        case .array, .object: preconditionFailure("Containers are not leaves")
        }
    }
    // Apart from each other and from the simple cases to keep the recursion's frames small.
    private static func array(_ values: [JSON], numbers: CBORFromJSONOptions.NumberPolicy, meter: inout JSONWorkMeter) throws -> CBOR {
        var items: [CBOR] = []
        items.reserveCapacity(values.count)
        for index in values.indices { items.append(try item(values[index], numbers: numbers, meter: &meter)) }
        return .array(items)
    }
    private static func map(_ object: JSONObject, numbers: CBORFromJSONOptions.NumberPolicy, meter: inout JSONWorkMeter) throws -> CBOR {
        var entries: [CBORMap.Entry] = []
        entries.reserveCapacity(object.count)
        for index in object.indices {
            let name = try key(object[index].key, meter: &meter)
            append(name, try item(object[index].value, numbers: numbers, meter: &meter), to: &entries)
        }
        return try map(entries)
    }
    private static func key(_ key: JSONKey, meter: inout JSONWorkMeter) throws -> CBOR {
        try meter.work(UInt64(key.string.utf8.count))
        return .text(key.string)
    }
    private static func append(_ key: CBOR, _ value: CBOR, to entries: inout [CBORMap.Entry]) { entries.append(.init(key: key, value: value)) }
    private static func map(_ entries: [CBORMap.Entry]) throws -> CBOR {
        guard let map = CBORMap(unique: entries) else { throw JSONFailure(.syntax, code: .duplicateKey) }
        return .map(map)
    }
}

extension JSON {
    /// Converts a CBOR data item.
    ///
    /// Text, arrays, maps with text keys, `true`, `false`, `null` and all finite numbers
    /// have a JSON form. Byte strings, other keys, most tags, `undefined`, NaN and
    /// infinities do not: they are an error unless the options choose a substitute.
    ///
    /// ```swift
    /// let strict = try JSON(item)
    /// let readable = try JSON(item, options: .substituting)
    /// ```
    ///
    /// - Parameters:
    ///   - cbor: The data item.
    ///   - options: Limits and substitutes.
    /// - Throws: `JSONAccessFailure` with the path of the first value JSON cannot hold;
    ///   `JSONFailure` for an exceeded limit or cancellation.
    public init(_ cbor: CBOR, options: CBORToJSONOptions = .strict) throws {
        var meter = try JSONWorkMeter(limits: options.limits, domain: .cbor)
        self = try CBORToJSON(options: options).convert(cbor, meter: &meter)
        try meter.checkpoint()
    }
}

package struct CBORToJSON {
    let options: CBORToJSONOptions
    package init(options: CBORToJSONOptions) { self.options = options }

    package func convert(_ item: CBOR, meter: inout JSONWorkMeter) throws -> JSON {
        var path: [JSONLocationComponent] = []
        do { return try value(item, depth: 0, hint: .expectedBase64URL, path: &path, meter: &meter) }
        catch let failure as JSONFailure where failure.category == .conversion || failure.category == .syntax {
            throw JSONAccessFailure(cause: failure, path: path)
        }
    }
    private func refuse(_ code: JSONFailure.Code) -> JSONFailure { .init(.conversion, code: code) }

    /// `path` keeps the position of a failure; `hint` is the innermost of the tags 21 to 23.
    /// The branches are functions of their own to keep the recursion's frames small. They
    /// stay out of line because the optimizer otherwise unrolls several levels into one frame of 4 KB.
    @inline(never) private func value(_ item: CBOR, depth: UInt64, hint: CBORTag, path: inout [JSONLocationComponent], meter: inout JSONWorkMeter) throws -> JSON {
        try meter.work()
        // Matching without a payload keeps copies of it out of this frame.
        switch item {
        case .tagged: return try tagged(item, depth: depth + 1, hint: hint, path: &path, meter: &meter)
        case .array: return try array(item, depth: depth + 1, hint: hint, path: &path, meter: &meter)
        case .map: return try object(item, depth: depth + 1, hint: hint, path: &path, meter: &meter)
        default: return try leaf(item, hint: hint, meter: &meter)
        }
    }
    @inline(never) private func tagged(_ item: CBOR, depth: UInt64, hint: CBORTag, path: inout [JSONLocationComponent], meter: inout JSONWorkMeter) throws -> JSON {
        guard case .tagged(let tag, let content) = item else { preconditionFailure("Only for tagged items") }
        try meter.require(.maxDepth, depth)
        if let number = try number(tag, item, meter: &meter) { return number }
        return try value(content, depth: depth, hint: try self.hint(tag, within: hint), path: &path, meter: &meter)
    }
    private func number(_ tag: CBORTag, _ item: CBOR, meter: inout JSONWorkMeter) throws -> JSON? {
        switch tag {
        case .positiveBignum, .negativeBignum, .decimalFraction, .bigfloat:
            guard let number = try item.exactNumber(meter: &meter) else { throw refuse(.invalidNumber) }
            try admitNode(meter: &meter)
            return .number(number)
        default: return nil
        }
    }
    /// The hint below a tag that the options allow to drop.
    private func hint(_ tag: CBORTag, within hint: CBORTag) throws -> CBORTag {
        switch tag {
        case .selfDescribedCBOR: return hint
        case .expectedBase64URL, .expectedBase64, .expectedBase16:
            guard options.bytes == .text || options.tags == .dropTag else { throw refuse(.unrepresentableTag) }
            return tag
        default:
            guard options.tags == .dropTag else { throw refuse(.unrepresentableTag) }
            return hint
        }
    }
    private func admitNode(meter: inout JSONWorkMeter) throws { try meter.charge(.nodes); try meter.retain(JSONLogicalWeights.node) }
    private func open(_ count: Int, _ metric: JSONResourceMetric, weight: UInt64, depth: UInt64, meter: inout JSONWorkMeter) throws {
        try admitNode(meter: &meter)
        try meter.require(.maxDepth, depth); try meter.require(metric, UInt64(count))
        try meter.retain(UInt64(count) * weight)
    }
    @inline(never) private func array(_ item: CBOR, depth: UInt64, hint: CBORTag, path: inout [JSONLocationComponent], meter: inout JSONWorkMeter) throws -> JSON {
        guard case .array(let items) = item else { preconditionFailure("Only for arrays") }
        try open(items.count, .arrayItems, weight: JSONLogicalWeights.arraySlot, depth: depth, meter: &meter)
        var values: [JSON] = []
        for index in items.indices {
            enter(.index(index), &path)
            values.append(try value(items[index], depth: depth, hint: hint, path: &path, meter: &meter))
            path.removeLast()
        }
        return .array(values)
    }
    @inline(never) private func object(_ item: CBOR, depth: UInt64, hint: CBORTag, path: inout [JSONLocationComponent], meter: inout JSONWorkMeter) throws -> JSON {
        let entries = entries(item)
        try open(entries.count, .objectMembers, weight: JSONLogicalWeights.member, depth: depth, meter: &meter)
        var members: [JSONMember] = []
        members.reserveCapacity(entries.count)
        for index in 0..<entries.count {
            let key = try enter(entries, index, &path, meter: &meter)
            append(key, try value(content(entries, index), depth: depth, hint: hint, path: &path, meter: &meter), to: &members)
            path.removeLast()
        }
        return try object(members, meter: &meter)
    }
    private func entries(_ item: CBOR) -> [CBORMap.Entry] {
        guard case .map(let map) = item else { preconditionFailure("Only for maps") }
        return map.entries
    }
    private func content(_ entries: [CBORMap.Entry], _ index: Int) -> CBOR { entries[index].value }
    private func append(_ key: JSONKey, _ value: JSON, to members: inout [JSONMember]) { members.append(JSONMember(key, value: value)) }
    private func object(_ members: [JSONMember], meter: inout JSONWorkMeter) throws -> JSON {
        .object(try JSONObject.indexed(admitted: members, meter: &meter))
    }
    private func enter(_ component: JSONLocationComponent, _ path: inout [JSONLocationComponent]) { path.append(component) }
    private func enter(_ entries: [CBORMap.Entry], _ index: Int, _ path: inout [JSONLocationComponent], meter: inout JSONWorkMeter) throws -> JSONKey {
        let key = try admittedKey(entries[index].key, meter: &meter)
        path.append(.key(key))
        return key
    }
    @inline(never) private func leaf(_ item: CBOR, hint: CBORTag, meter: inout JSONWorkMeter) throws -> JSON {
        try admitNode(meter: &meter)
        switch item {
        case .integer(let integer): return .number(JSONNumber(integer: integer.value))
        case .float:
            if let number = try item.exactNumber(meter: &meter) { return .number(number) }
            guard options.missingValues == .null else { throw refuse(.unrepresentableFloat) }
            return .null
        case .text(let text):
            try JSONAdmission.text(text, meter: &meter, owned: true)
            return .string(text)
        case .bytes(let bytes):
            guard options.bytes == .text else { throw refuse(.unrepresentableBytes) }
            let text = try encoded(bytes, as: hint, meter: &meter)
            try JSONAdmission.text(text, meter: &meter, owned: true)
            return .string(text)
        case .simple(.null): return .null
        case .simple(.true): return .boolean(true)
        case .simple(.false): return .boolean(false)
        case .simple:
            guard options.missingValues == .null else { throw refuse(.unrepresentableSimpleValue) }
            return .null
        case .array, .map, .tagged: preconditionFailure("Containers are not leaves")
        }
    }
    private func admittedKey(_ key: CBOR, meter: inout JSONWorkMeter) throws -> JSONKey {
        let name = try self.key(key)
        try JSONAdmission.text(name, key: true, meter: &meter, owned: true)
        return JSONKey(name)
    }
    private func key(_ key: CBOR) throws -> String {
        switch key {
        case .text(let text): return text
        case .integer(let integer) where options.keys == .integersAsText: return integer.description
        default: throw refuse(.unrepresentableKey)
        }
    }
    private func encoded(_ bytes: [UInt8], as hint: CBORTag, meter: inout JSONWorkMeter) throws -> String {
        let base16 = hint == .expectedBase16
        let count = base16 ? 2 * bytes.count : (bytes.count + 2) / 3 * 4
        // The text is limited like any other; check before it is built.
        try meter.require(.stringBytes, UInt64(base16 || hint == .expectedBase64 ? count : (4 * bytes.count + 2) / 3))
        try meter.work(UInt64(count))
        var output: [UInt8] = []
        output.reserveCapacity(count)
        if base16 {
            let digits = Array("0123456789ABCDEF".utf8)
            for byte in bytes { output.append(digits[Int(byte >> 4)]); output.append(digits[Int(byte & 15)]) }
            return String(decoding: output, as: UTF8.self)
        }
        let standard = hint == .expectedBase64
        let digits = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789\(standard ? "+/" : "-_")".utf8)
        var index = 0
        while index < bytes.count {
            let rest = min(3, bytes.count - index)
            var group: UInt32 = 0
            for offset in 0..<3 { group = group << 8 | (offset < rest ? UInt32(bytes[index + offset]) : 0) }
            for position in 0...rest { output.append(digits[Int(group >> UInt32(18 - 6 * position)) & 63]) }
            if standard { for _ in rest..<3 { output.append(61) } }
            index += 3
        }
        return String(decoding: output, as: UTF8.self)
    }
}
