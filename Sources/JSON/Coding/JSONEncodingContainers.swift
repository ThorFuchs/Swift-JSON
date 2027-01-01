// SPDX-License-Identifier: Apache-2.0
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
struct JSONKeyedEncodingContainer<Key: CodingKey>: KeyedEncodingContainerProtocol {
    let encoder: JSONNativeEncoder
    var codingPath: [any CodingKey] { encoder.codingPath }
    private func storage() throws -> JSONEncodingBox {
        try encoder.state.check()
        guard case .keyed = encoder.box.storage else { throw JSONFailure(.configuration, code: .invalidOperation) }
        return encoder.box
    }
    private func child(_ key: any CodingKey) throws -> JSONNativeEncoder {
        let storage = try storage()
        let child = try encoder.child(.key(key))
        try storage.setKeyedMember(JSONKey(encoder.state.jsonName(key), meter: &encoder.state.meter), slot: .box(child.box), meter: &encoder.state.meter)
        return child
    }
    /// Stores a finished value under `key` without a child encoder.
    private func set(_ value: JSON, forKey key: any CodingKey) throws {
        let storage = try storage()
        try encoder.admitChild(checked: true)
        try JSONNativeEncoder.admitElements(of: value, below: encoder.depth + 1, state: encoder.state)
        let jsonKey = try JSONKey(encoder.state.jsonName(key), meter: &encoder.state.meter)
        try JSONAdmission.value(value, meter: &encoder.state.meter, owned: true)
        try storage.setKeyedMember(jsonKey, slot: .value(value), meter: &encoder.state.meter)
    }
    private func set(_ values: JSONEncodingScalarArray, forKey key: any CodingKey) throws {
        let storage = try storage()
        try encoder.admitChild(checked: true)
        if values.count > 0 { try encoder.state.meter.require(.maxDepth, UInt64(encoder.depth) + 2) }
        let jsonKey = try JSONKey(encoder.state.jsonName(key), meter: &encoder.state.meter)
        try JSONAdmission.scalarArray(count: values.count, element: { values[$0] }, meter: &encoder.state.meter, owned: true)
        try storage.setKeyedMember(jsonKey, slot: .scalars(values), meter: &encoder.state.meter)
    }
    mutating func encodeNil(forKey key: Key) throws { try set(.null, forKey: key) }
    mutating func encode(_ value: Bool, forKey key: Key) throws { try set(.boolean(value), forKey: key) }
    mutating func encode(_ value: String, forKey key: Key) throws { try set(.string(value), forKey: key) }
    mutating func encode(_ value: Double, forKey key: Key) throws {
        try set(JSONNativeEncoder.floating(value, state: encoder.state, path: { encoder.path(appending: .key(key)) }), forKey: key)
    }
    mutating func encode(_ value: Float, forKey key: Key) throws {
        try set(JSONNativeEncoder.floating(value, state: encoder.state, path: { encoder.path(appending: .key(key)) }), forKey: key)
    }
    mutating func encode(_ value: Int, forKey key: Key) throws { try set(.number(JSONNumber(integer: value)), forKey: key) }
    mutating func encode(_ value: Int8, forKey key: Key) throws { try set(.number(JSONNumber(integer: value)), forKey: key) }
    mutating func encode(_ value: Int16, forKey key: Key) throws { try set(.number(JSONNumber(integer: value)), forKey: key) }
    mutating func encode(_ value: Int32, forKey key: Key) throws { try set(.number(JSONNumber(integer: value)), forKey: key) }
    mutating func encode(_ value: Int64, forKey key: Key) throws { try set(.number(JSONNumber(integer: value)), forKey: key) }
    mutating func encode(_ value: UInt, forKey key: Key) throws { try set(.number(JSONNumber(integer: value)), forKey: key) }
    mutating func encode(_ value: UInt8, forKey key: Key) throws { try set(.number(JSONNumber(integer: value)), forKey: key) }
    mutating func encode(_ value: UInt16, forKey key: Key) throws { try set(.number(JSONNumber(integer: value)), forKey: key) }
    mutating func encode(_ value: UInt32, forKey key: Key) throws { try set(.number(JSONNumber(integer: value)), forKey: key) }
    mutating func encode(_ value: UInt64, forKey key: Key) throws { try set(.number(JSONNumber(integer: value)), forKey: key) }
    mutating func encode<T: Encodable>(_ value: T, forKey key: Key) throws {
        if let values = JSONEncodingScalarArray(value) { try set(values, forKey: key); return }
        if let scalar = try JSONNativeEncoder.scalar(value, depth: encoder.depth + 1, state: encoder.state, path: { encoder.path(appending: .key(key)) }) { try set(scalar, forKey: key); return }
        var child = try child(key)
        defer { encoder.recycle(&child) }
        try JSONNativeEncoder.encodeCaller(value, to: child)
    }
    mutating func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type, forKey key: Key) -> KeyedEncodingContainer<NestedKey> {
        var result: JSONNativeEncoder = encoder
        encoder.state.latch { result = try child(key) }
        return result.container(keyedBy: type)
    }
    mutating func nestedUnkeyedContainer(forKey key: Key) -> any UnkeyedEncodingContainer {
        var result: JSONNativeEncoder = encoder
        encoder.state.latch { result = try child(key) }
        return result.unkeyedContainer()
    }
    mutating func superEncoder() -> any Encoder {
        var result: JSONNativeEncoder = encoder
        encoder.state.latch { result = try child(JSONCodingKey("super") as any CodingKey) }
        return result
    }
    mutating func superEncoder(forKey key: Key) -> any Encoder {
        var result: JSONNativeEncoder = encoder
        encoder.state.latch { result = try child(key) }
        return result
    }
}
struct JSONUnkeyedEncodingContainer: UnkeyedEncodingContainer {
    let encoder: JSONNativeEncoder
    var codingPath: [any CodingKey] { encoder.codingPath }
    var count: Int { encoder.box.unkeyedCount ?? 0 }
    /// Admits one more element and returns the current count.
    private func admitElement() throws -> Int {
        try encoder.state.check()
        guard let count = encoder.box.unkeyedCount else { throw JSONFailure(.configuration, code: .invalidOperation) }
        try encoder.state.meter.require(.arrayItems, UInt64(count) + 1)
        return count
    }
    private func child() throws -> JSONNativeEncoder {
        let child = try encoder.child(.index(admitElement()))
        try encoder.state.meter.work()
        try encoder.state.meter.retain(JSONLogicalWeights.arraySlot); encoder.box.append(.box(child.box))
        return child
    }
    /// Appends a finished value without a child encoder.
    private func append(_ value: JSON) throws {
        _ = try admitElement()
        try encoder.admitChild(checked: true)
        try JSONNativeEncoder.admitElements(of: value, below: encoder.depth + 1, state: encoder.state)
        try encoder.state.meter.work()
        try encoder.state.meter.retain(JSONLogicalWeights.arraySlot)
        try JSONAdmission.value(value, meter: &encoder.state.meter, owned: true)
        encoder.box.append(.value(value))
    }
    private func append(_ values: JSONEncodingScalarArray) throws {
        _ = try admitElement()
        try encoder.admitChild(checked: true)
        if values.count > 0 { try encoder.state.meter.require(.maxDepth, UInt64(encoder.depth) + 2) }
        try encoder.state.meter.work()
        try encoder.state.meter.retain(JSONLogicalWeights.arraySlot)
        try JSONAdmission.scalarArray(count: values.count, element: { values[$0] }, meter: &encoder.state.meter, owned: true)
        encoder.box.append(.scalars(values))
    }
    /// The path of the next element; callers pass it as a non-escaping closure literal,
    /// so building no path allocates nothing.
    private func path() -> [any CodingKey] { encoder.path(appending: .index(count)) }
    mutating func encodeNil() throws { try append(.null) }
    mutating func encode(_ value: Bool) throws { try append(.boolean(value)) }
    mutating func encode(_ value: String) throws { try append(.string(value)) }
    mutating func encode(_ value: Double) throws { try append(JSONNativeEncoder.floating(value, state: encoder.state, path: { path() })) }
    mutating func encode(_ value: Float) throws { try append(JSONNativeEncoder.floating(value, state: encoder.state, path: { path() })) }
    mutating func encode(_ value: Int) throws { try append(.number(JSONNumber(integer: value))) }
    mutating func encode(_ value: Int8) throws { try append(.number(JSONNumber(integer: value))) }
    mutating func encode(_ value: Int16) throws { try append(.number(JSONNumber(integer: value))) }
    mutating func encode(_ value: Int32) throws { try append(.number(JSONNumber(integer: value))) }
    mutating func encode(_ value: Int64) throws { try append(.number(JSONNumber(integer: value))) }
    mutating func encode(_ value: UInt) throws { try append(.number(JSONNumber(integer: value))) }
    mutating func encode(_ value: UInt8) throws { try append(.number(JSONNumber(integer: value))) }
    mutating func encode(_ value: UInt16) throws { try append(.number(JSONNumber(integer: value))) }
    mutating func encode(_ value: UInt32) throws { try append(.number(JSONNumber(integer: value))) }
    mutating func encode(_ value: UInt64) throws { try append(.number(JSONNumber(integer: value))) }
    mutating func encode<T: Encodable>(_ value: T) throws {
        if let values = JSONEncodingScalarArray(value) { try append(values); return }
        if let scalar = try JSONNativeEncoder.scalar(value, depth: encoder.depth + 1, state: encoder.state, path: { path() }) { try append(scalar); return }
        var child = try child()
        defer { encoder.recycle(&child) }
        try JSONNativeEncoder.encodeCaller(value, to: child)
    }
    mutating func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type) -> KeyedEncodingContainer<NestedKey> {
        var result: JSONNativeEncoder = encoder
        encoder.state.latch { result = try child() }
        return result.container(keyedBy: type)
    }
    mutating func nestedUnkeyedContainer() -> any UnkeyedEncodingContainer {
        var result: JSONNativeEncoder = encoder
        encoder.state.latch { result = try child() }
        return result.unkeyedContainer()
    }
    mutating func superEncoder() -> any Encoder {
        var result: JSONNativeEncoder = encoder
        encoder.state.latch { result = try child() }
        return result
    }
}
struct JSONSingleEncodingContainer: SingleValueEncodingContainer {
    let encoder: JSONNativeEncoder
    var codingPath: [any CodingKey] { encoder.codingPath }
    mutating func encodeNil() throws { try encoder.set(.null) }
    mutating func encode<T: Encodable>(_ value: T) throws { try encoder.encode(value) }
    mutating func encode(_ value: Bool) throws { try encoder.set(.boolean(value)) }
    mutating func encode(_ value: String) throws { try encoder.set(.string(value)) }
    mutating func encode(_ value: Double) throws { try encoder.floating(value) }
    mutating func encode(_ value: Float) throws { try encoder.floating(value) }
    mutating func encode(_ value: Int) throws { try encoder.set(.number(JSONNumber(integer: value))) }
    mutating func encode(_ value: Int8) throws { try encoder.set(.number(JSONNumber(integer: value))) }
    mutating func encode(_ value: Int16) throws { try encoder.set(.number(JSONNumber(integer: value))) }
    mutating func encode(_ value: Int32) throws { try encoder.set(.number(JSONNumber(integer: value))) }
    mutating func encode(_ value: Int64) throws { try encoder.set(.number(JSONNumber(integer: value))) }
    mutating func encode(_ value: UInt) throws { try encoder.set(.number(JSONNumber(integer: value))) }
    mutating func encode(_ value: UInt8) throws { try encoder.set(.number(JSONNumber(integer: value))) }
    mutating func encode(_ value: UInt16) throws { try encoder.set(.number(JSONNumber(integer: value))) }
    mutating func encode(_ value: UInt32) throws { try encoder.set(.number(JSONNumber(integer: value))) }
    mutating func encode(_ value: UInt64) throws { try encoder.set(.number(JSONNumber(integer: value))) }
}
