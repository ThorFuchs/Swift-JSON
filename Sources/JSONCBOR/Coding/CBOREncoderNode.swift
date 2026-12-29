// SPDX-License-Identifier: Apache-2.0
import JSON
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// One value that is being encoded. Containers that outlive a call keep filling it.
final class CBOREncoderNode: Encoder {
    /// A finished item, or a node that nested containers may still fill.
    enum Slot { case item(CBOR), node(CBOREncoderNode) }
    enum Storage { case unset, item(CBOR), map([(key: CBOR, value: Slot)]), array([Slot]) }
    private(set) var storage: Storage = .unset
    /// Positions of the keys of a map too large to search.
    private var positions: [CBOR: Int] = [:]
    let state: CBORCodingState
    let path: CBORCodingPath
    let depth: UInt64
    var codingPath: [any CodingKey] { path.keys }
    var userInfo: [CodingUserInfoKey: Any] { state.userInfo }

    init(state: CBORCodingState, path: CBORCodingPath = .root, depth: UInt64 = 0) {
        self.state = state; self.path = path; self.depth = depth
    }
    static func item<T: Encodable>(_ value: T, state: CBORCodingState) throws -> CBOR {
        let node = CBOREncoderNode(state: state)
        try node.encode(value)
        try state.check()
        let item = try node.finished()
        try state.meter.checkpoint()
        return item
    }
    private func finished() throws -> CBOR {
        try state.meter.work()
        func item(_ slot: Slot) throws -> CBOR {
            switch slot {
            case .item(let item): return item
            case .node(let node): return try node.finished()
            }
        }
        switch storage {
        case .unset:
            throw EncodingError.invalidValue("unset", .init(codingPath: codingPath, debugDescription: "No value was encoded"))
        case .item(let item): return item
        case .array(let slots): return .array(try slots.map(item))
        case .map(let entries):
            guard let map = CBORMap(unique: try entries.map { .init(key: $0.key, value: try item($0.value)) }) else {
                throw JSONFailure(.syntax, code: .duplicateKey)
            }
            return .map(map)
        }
    }
    func container<Key: CodingKey>(keyedBy type: Key.Type) -> KeyedEncodingContainer<Key> {
        state.latch { try open(map: true) }
        return KeyedEncodingContainer(CBORKeyedEncodingContainer<Key>(node: self))
    }
    func unkeyedContainer() -> any UnkeyedEncodingContainer {
        state.latch { try open(map: false) }
        return CBORUnkeyedEncodingContainer(node: self)
    }
    func singleValueContainer() -> any SingleValueEncodingContainer { CBORSingleValueEncodingContainer(node: self) }
    private func open(map: Bool) throws {
        try state.check()
        switch storage {
        case .unset:
            try admitNode(); try state.meter.require(.maxDepth, depth + 1)
            storage = map ? .map([]) : .array([])
        case .map where map: break
        case .array where !map: break
        default:
            throw EncodingError.invalidValue("container", .init(codingPath: codingPath, debugDescription: "Conflicting containers"))
        }
    }
    private func admitNode() throws { try state.meter.charge(.nodes); try state.meter.retain(JSONLogicalWeights.node) }

    func set(_ item: CBOR) throws {
        try state.check()
        guard case .unset = storage else {
            throw EncodingError.invalidValue(item, .init(codingPath: codingPath, debugDescription: "Value encoded twice"))
        }
        try admit(item, depth: depth)
        storage = .item(item)
    }
    /// Charges a finished item, with everything in it, once.
    private func admit(_ item: CBOR, key: Bool = false, depth: UInt64) throws {
        try state.meter.work(); try admitNode()
        switch item {
        case .array(let items):
            try open(items.count, .arrayItems, depth: depth + 1)
            for index in items.indices { try admit(items[index], depth: depth + 1) }
        case .map(let map): try admit(map, depth: depth + 1)
        case .tagged(_, let content):
            try state.meter.require(.maxDepth, depth + 1); try admit(content, depth: depth + 1)
        default: try admit(leaf: item, key: key)
        }
    }
    private func open(_ count: Int, _ metric: JSONResourceMetric, depth: UInt64) throws {
        try state.meter.require(.maxDepth, depth); try state.meter.require(metric, UInt64(count))
    }
    private func admit(_ map: CBORMap, depth: UInt64) throws {
        try open(map.count, .objectMembers, depth: depth)
        for index in map.entries.indices {
            try admit(map.entries[index].key, key: true, depth: depth); try admit(map.entries[index].value, depth: depth)
        }
    }
    private func admit(leaf item: CBOR, key: Bool) throws {
        switch item {
        case .text(let text): try JSONAdmission.text(text, key: key, meter: &state.meter, owned: true)
        case .bytes(let bytes):
            let count = UInt64(bytes.count)
            try state.meter.require(key ? .keyBytes : .stringBytes, count)
            try state.meter.work(count); try state.meter.charge(.aggregateTextBytes, count); try state.meter.retain(count)
        default: break
        }
    }
    func encode<T: Encodable>(_ value: T) throws {
        if let item = try item(for: value) { try set(item); return }
        if let dictionary = value as? any JSONVerbatimKeyedEncodable { try dictionary.encodeVerbatimKeys(to: self) }
        else { try value.encode(to: self) }
        // As in Foundation, a model that encodes nothing is an empty map.
        if case .unset = storage { try open(map: true) }
    }
    /// The item for a type with its own CBOR form, else nil.
    private func item<T: Encodable>(for value: T) throws -> CBOR? {
        if T.self == String.self { return .text(value as! String) }
        if T.self == Bool.self { return .boolean(value as! Bool) }
        if T.self == Int.self { return .integer(CBORInteger(value as! Int)) }
        if T.self == Double.self { return .float(value as! Double) }
        if T.self == Float.self { return .float(Double(value as! Float)) }
        if T.self == Data.self { return .bytes([UInt8](value as! Data)) }
        if T.self == Date.self { return try item(date: value as! Date) }
        if T.self == CBOR.self { return (value as! CBOR) }
        if T.self == JSON.self { return try CBOR.item(value as! JSON, numbers: .exact, meter: &state.meter) }
        if T.self == JSONObject.self { return try CBOR.item(.object(value as! JSONObject), numbers: .exact, meter: &state.meter) }
        if T.self == JSONNumber.self { return try CBOR.item(value as! JSONNumber, policy: .exact, meter: &state.meter) }
        if T.self == Decimal.self {
            var value = value as! Decimal
            guard !value.isNaN else { return .float(.nan) }
            return try CBOR.item(JSONNumber.parse(JSONDecimalBridge.text(&value), meter: &state.meter), policy: .exact, meter: &state.meter)
        }
        if T.self == URL.self { return .text((value as! URL).absoluteString) }
        if CBORCodingState.isStandardInteger(T.self), let integer = value as? any BinaryInteger { return try item(integer: integer) }
        return nil
    }
    private func item(integer value: some BinaryInteger) throws -> CBOR {
        if let integer = CBORInteger(exactly: value) { return .integer(integer) }
        let digits = String(value.magnitude).utf8.map { $0 - 48 }
        return try CBORBignum.item(negative: value < 0, digits: digits, zeros: 0, meter: &state.meter)
    }
    private func item(date: Date) throws -> CBOR {
        let seconds = date.timeIntervalSince1970
        let number: CBOR = Int64(exactly: seconds).map { .integer(CBORInteger($0)) } ?? .float(seconds)
        if case .custom(let encode, _) = state.dates { return try encode(date) }
        guard seconds.isFinite else {
            // Not the date itself: Foundation cannot describe it.
            throw EncodingError.invalidValue(seconds, .init(codingPath: codingPath, debugDescription: "A date needs a finite number"))
        }
        switch state.dates {
        case .custom(let encode, _): return try encode(date)
        case .secondsSince1970: return number
        case .epochTime: return .tagged(.epochTime, number)
        case .iso8601:
            guard seconds >= -62_167_219_200, seconds < 253_402_300_800 else {
                throw EncodingError.invalidValue(date, .init(codingPath: codingPath, debugDescription: "RFC 3339 years are 0000 to 9999"))
            }
            return .tagged(.dateTimeText, .text(date.ISO8601Format(CBORDateText.style)))
        }
    }
    // MARK: Children
    private func child(_ path: CBORCodingPath) throws -> CBOREncoderNode {
        try state.meter.require(.maxDepth, depth + 1)
        return CBOREncoderNode(state: state, path: path, depth: depth + 1)
    }
    func child(forKey key: any CodingKey) throws -> CBOREncoderNode {
        try state.check()
        let node = try child(.key(key, path))
        try put(.node(node), forKey: key)
        return node
    }
    /// Encodes a member; a value with its own CBOR form needs no node.
    func encode<T: Encodable>(_ value: T, forKey key: any CodingKey) throws {
        guard let item = try member(value) else { try child(forKey: key).encode(value); return }
        try put(.item(item), forKey: key)
    }
    /// Encodes an element, as ``encode(_:forKey:)`` does a member.
    func append<T: Encodable>(_ value: T) throws {
        guard let item = try member(value) else { try appendChild().encode(value); return }
        try put(.item(item))
    }
    /// The admitted item for a member, or nil when it needs a node for itself or for its path.
    private func member<T: Encodable>(_ value: T) throws -> CBOR? {
        guard T.self != Date.self, let item = try item(for: value) else { return nil }
        try state.check(); try state.meter.require(.maxDepth, depth + 1)
        try admit(item, depth: depth + 1)
        return item
    }
    /// A key that is encoded again replaces its value.
    private func put(_ slot: Slot, forKey key: any CodingKey) throws {
        guard case .map(var entries) = storage else { throw JSONFailure(.configuration, code: .invalidOperation) }
        let mapKey = try state.mapKey(key)
        storage = .unset  // Moved out while it changes, so the array is never copied.
        defer { storage = .map(entries) }
        if let position = position(of: mapKey, in: entries) { entries[position].value = slot; return }
        try state.meter.require(.objectMembers, UInt64(entries.count) + 1)
        try admit(mapKey, key: true, depth: depth + 1); try state.meter.retain(JSONLogicalWeights.member)
        entries.append((mapKey, slot))
        if entries.count > Self.searched { positions[mapKey] = entries.count - 1 }
    }
    private static let searched = 8
    private func position(of key: CBOR, in entries: [(key: CBOR, value: Slot)]) -> Int? {
        for position in entries.indices.prefix(Self.searched) where entries[position].key == key { return position }
        return positions[key]
    }
    var count: Int { if case .array(let slots) = storage { return slots.count }; return 0 }
    func appendChild() throws -> CBOREncoderNode {
        try state.check()
        let node = try child(.index(count, path))
        try put(.node(node))
        return node
    }
    private func put(_ slot: Slot) throws {
        guard case .array(var slots) = storage else { throw JSONFailure(.configuration, code: .invalidOperation) }
        try state.meter.require(.arrayItems, UInt64(slots.count) + 1); try state.meter.retain(JSONLogicalWeights.arraySlot)
        storage = .unset
        slots.append(slot)
        storage = .array(slots)
    }
}

/// RFC 3339 text in UTC with milliseconds.
enum CBORDateText {
    static let style = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    /// Fractions of a second are optional in RFC 3339.
    static func parse(_ text: String) -> Date? {
        (try? style.parse(text)) ?? (try? Date.ISO8601FormatStyle().parse(text))
    }
}

private struct CBORKeyedEncodingContainer<Key: CodingKey>: KeyedEncodingContainerProtocol {
    let node: CBOREncoderNode
    var codingPath: [any CodingKey] { node.codingPath }
    /// Keeps a container usable after a failure that a later call reports.
    private func latched(_ make: () throws -> CBOREncoderNode) -> CBOREncoderNode {
        var result: CBOREncoderNode?
        node.state.latch { result = try make() }
        return result ?? CBOREncoderNode(state: node.state)
    }
    mutating func encodeNil(forKey key: Key) throws { try node.child(forKey: key).set(.null) }
    mutating func encode<T: Encodable>(_ value: T, forKey key: Key) throws { try node.encode(value, forKey: key) }
    // The standard library's defaults for 128 bits are failures.
    mutating func encode(_ value: Int128, forKey key: Key) throws { try node.encode(value, forKey: key) }
    mutating func encode(_ value: UInt128, forKey key: Key) throws { try node.encode(value, forKey: key) }
    mutating func nestedContainer<Nested: CodingKey>(keyedBy type: Nested.Type, forKey key: Key) -> KeyedEncodingContainer<Nested> {
        latched { try node.child(forKey: key) }.container(keyedBy: type)
    }
    mutating func nestedUnkeyedContainer(forKey key: Key) -> any UnkeyedEncodingContainer {
        latched { try node.child(forKey: key) }.unkeyedContainer()
    }
    mutating func superEncoder() -> any Encoder { latched { try node.child(forKey: JSONCodingKey("super")) } }
    mutating func superEncoder(forKey key: Key) -> any Encoder { latched { try node.child(forKey: key) } }
}
private struct CBORUnkeyedEncodingContainer: UnkeyedEncodingContainer {
    let node: CBOREncoderNode
    var codingPath: [any CodingKey] { node.codingPath }
    var count: Int { node.count }
    private func latched() -> CBOREncoderNode {
        var result: CBOREncoderNode?
        node.state.latch { result = try node.appendChild() }
        return result ?? CBOREncoderNode(state: node.state)
    }
    mutating func encodeNil() throws { try node.appendChild().set(.null) }
    mutating func encode<T: Encodable>(_ value: T) throws { try node.append(value) }
    mutating func encode(_ value: Int128) throws { try node.append(value) }
    mutating func encode(_ value: UInt128) throws { try node.append(value) }
    mutating func nestedContainer<Nested: CodingKey>(keyedBy type: Nested.Type) -> KeyedEncodingContainer<Nested> {
        latched().container(keyedBy: type)
    }
    mutating func nestedUnkeyedContainer() -> any UnkeyedEncodingContainer { latched().unkeyedContainer() }
    mutating func superEncoder() -> any Encoder { latched() }
}
private struct CBORSingleValueEncodingContainer: SingleValueEncodingContainer {
    let node: CBOREncoderNode
    var codingPath: [any CodingKey] { node.codingPath }
    mutating func encodeNil() throws { try node.set(.null) }
    mutating func encode<T: Encodable>(_ value: T) throws { try node.encode(value) }
    mutating func encode(_ value: Int128) throws { try node.encode(value) }
    mutating func encode(_ value: UInt128) throws { try node.encode(value) }
}
