// SPDX-License-Identifier: Apache-2.0
import JSON
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// A decoder over one data item.
final class CBORDecoderNode: Decoder {
    let item: CBOR
    let state: CBORCodingState
    let path: CBORCodingPath
    private let depth: UInt64
    var codingPath: [any CodingKey] { path.keys }
    var userInfo: [CodingUserInfoKey: Any] { state.userInfo }

    init(_ item: CBOR, state: CBORCodingState, path: CBORCodingPath = .root, depth: UInt64 = 0) {
        // The marker for self-described CBOR has no meaning of its own.
        var item = item
        while case .tagged(.selfDescribedCBOR, let content) = item { item = content }
        self.item = item; self.state = state; self.path = path; self.depth = depth
    }
    func child(_ item: CBOR, _ path: CBORCodingPath) throws -> CBORDecoderNode {
        try state.meter.require(.maxDepth, depth + 1)
        return CBORDecoderNode(item, state: state, path: path, depth: depth + 1)
    }
    func mismatch(_ type: Any.Type) -> DecodingError {
        let kind = switch item {
        case .integer: "an integer"
        case .bytes: "a byte string"
        case .text: "text"
        case .array: "an array"
        case .map: "a map"
        case .tagged(let tag, _): "an item with tag \(tag)"
        case .float: "a floating-point value"
        case .simple(let simple): simple.description
        }
        return .typeMismatch(type, .init(codingPath: codingPath, debugDescription: "Expected \(type), found \(kind)",
                                         underlyingError: JSONFailure(.typeMismatch, code: .wrongKind)))
    }
    func corrupted(_ description: String, _ error: (any Error)? = nil) -> DecodingError {
        .dataCorrupted(.init(codingPath: codingPath, debugDescription: description, underlyingError: error))
    }
    var isNil: Bool {
        if case .simple(let simple) = item { return simple == .null || simple == .undefined }
        return false
    }
    func container<Key: CodingKey>(keyedBy type: Key.Type) throws -> KeyedDecodingContainer<Key> {
        try state.check()
        guard case .map(let map) = item else { throw mismatch(CBORMap.self) }
        return KeyedDecodingContainer(CBORKeyedDecodingContainer<Key>(node: self, map: map))
    }
    func unkeyedContainer() throws -> any UnkeyedDecodingContainer {
        try state.check()
        guard case .array(let items) = item else { throw mismatch([CBOR].self) }
        return CBORUnkeyedDecodingContainer(node: self, items: items)
    }
    func singleValueContainer() throws -> any SingleValueDecodingContainer {
        try state.check()
        return CBORSingleValueDecodingContainer(node: self)
    }
    func decode<T: Decodable>(_ type: T.Type) throws -> T {
        try state.check()
        if let value = try own(type) { return value as! T }
        if let verbatim = type as? any JSONVerbatimKeyedDecodable.Type {
            let dictionary = try verbatim.decodeVerbatimKeys(from: self)
            // Swift equates canonically equivalent strings, and other keys have no text.
            if case .map(let map) = item, let count = (dictionary as? any CBORCountedDictionary)?.count, count != map.count {
                throw corrupted("The keys of this map do not fit a String dictionary")
            }
            return dictionary as! T
        }
        return try T(from: self)
    }
    /// The value of a type with its own CBOR form, else nil.
    private func own<T: Decodable>(_ type: T.Type) throws -> Any? {
        if type == String.self {
            guard case .text(let text) = item else { throw mismatch(type) }
            return text
        }
        if type == Bool.self {
            guard let value = item.booleanValue else { throw mismatch(type) }
            return value
        }
        if type == Double.self { return try floating(Double.self) }
        if type == Float.self { return try floating(Float.self) }
        if type == Data.self {
            guard case .bytes(let bytes) = item else { throw mismatch(type) }
            return Data(bytes)
        }
        if type == Date.self { return try date() }
        if type == CBOR.self { return item }
        if type == JSON.self {
            do { return try CBORToJSON(options: .strict).convert(item, meter: &state.meter) }
            catch let error as JSONAccessFailure { throw corrupted("This CBOR value has no JSON form", error) }
        }
        if type == JSONNumber.self { return try number(type) }
        if type == Decimal.self {
            if case .float(let value) = item, value.isNaN { return Decimal.nan }
            let number = try number(type)
            do { return try number.decimalValue(policy: .rounded, meter: &state.meter) }
            catch let error as JSONFailure where error.category == .conversion { throw corrupted("Decimal cannot represent this number", error) }
        }
        if type == URL.self {
            let text: String
            switch item {
            case .text(let content), .tagged(.uri, .text(let content)): text = content
            default: throw mismatch(type)
            }
            guard let url = URL(string: text) else { throw corrupted("Invalid URL") }
            return url
        }
        if CBORCodingState.isStandardInteger(type), let integer = type as? any FixedWidthInteger.Type { return try self.integer(integer) }
        return nil
    }
    private func number(_ type: Any.Type) throws -> JSONNumber {
        guard let number = try item.exactNumber(meter: &state.meter) else { throw mismatch(type) }
        return number
    }
    private func integer<T: FixedWidthInteger>(_ type: T.Type) throws -> Any {
        if case .integer(let integer) = item {
            guard let value = T(exactly: integer) else { throw corrupted("\(integer) does not fit \(type)") }
            return value
        }
        let number = try number(type)
        do { return try number.integer(as: type, meter: &state.meter) }
        catch let error as JSONFailure where error.category == .conversion { throw corrupted("This number does not fit \(type)", error) }
    }
    private func floating<T: BinaryFloatingPoint & LosslessStringConvertible>(_ type: T.Type) throws -> T {
        switch item {
        case .float(let value):
            let result = T(value)
            guard result.isFinite || !value.isFinite else { throw corrupted("\(value) does not fit \(type)") }
            return result
        case .integer(let integer): return T(integer.value)
        default:
            // Rounded once, from the exact decimal text.
            let text = try number(type).binaryConversionText(meter: &state.meter)
            guard let result = T(text), result.isFinite else { throw corrupted("This number does not fit \(type)") }
            return result
        }
    }
    private func date() throws -> Date {
        if case .custom(_, let decode) = state.dates { return try decode(item) }
        switch item {
        case .tagged(.epochTime, let content):
            switch content {
            case .integer(let seconds): return Date(timeIntervalSince1970: Double(seconds.value))
            case .float(let seconds) where seconds.isFinite: return Date(timeIntervalSince1970: seconds)
            default: throw corrupted("Tag 1 needs a finite number")
            }
        case .tagged(.dateTimeText, .text(let text)):
            try state.meter.work(UInt64(text.utf8.count))
            guard text.utf8.count <= 128, let date = CBORDateText.parse(text) else { throw corrupted("Invalid RFC 3339 date") }
            return date
        case .integer, .float:
            guard case .secondsSince1970 = state.dates else { throw mismatch(Date.self) }
            let seconds = try floating(Double.self)
            guard seconds.isFinite else { throw corrupted("A date needs a finite number") }
            return Date(timeIntervalSince1970: seconds)
        default: throw mismatch(Date.self)
        }
    }
}
private protocol CBORCountedDictionary { var count: Int { get } }
extension Dictionary: CBORCountedDictionary {}

private struct CBORKeyedDecodingContainer<Key: CodingKey>: KeyedDecodingContainerProtocol {
    let node: CBORDecoderNode
    let map: CBORMap
    var codingPath: [any CodingKey] { node.codingPath }
    var allKeys: [Key] { map.compactMap { node.state.codingKey($0.key, as: Key.self) } }
    private func find(_ key: any CodingKey) throws -> CBORDecoderNode? {
        try node.state.check()
        guard let value = map[try node.state.mapKey(key)] else { return nil }
        return try node.child(value, .key(key, node.path))
    }
    private func child(_ key: any CodingKey) throws -> CBORDecoderNode {
        guard let child = try find(key) else {
            throw DecodingError.keyNotFound(key, .init(codingPath: codingPath, debugDescription: "No value for the key \(key.intValue.map(String.init) ?? key.stringValue)"))
        }
        return child
    }
    func contains(_ key: Key) -> Bool {
        var result = false
        node.state.latch { result = map[try node.state.mapKey(key)] != nil }
        return result
    }
    func decodeNil(forKey key: Key) throws -> Bool { try child(key).isNil }
    func decode<T: Decodable>(_ type: T.Type, forKey key: Key) throws -> T { try child(key).decode(type) }
    // The standard library's defaults for 128 bits are failures.
    func decode(_ type: Int128.Type, forKey key: Key) throws -> Int128 { try child(key).decode(type) }
    func decode(_ type: UInt128.Type, forKey key: Key) throws -> UInt128 { try child(key).decode(type) }
    func nestedContainer<Nested: CodingKey>(keyedBy type: Nested.Type, forKey key: Key) throws -> KeyedDecodingContainer<Nested> {
        try child(key).container(keyedBy: type)
    }
    func nestedUnkeyedContainer(forKey key: Key) throws -> any UnkeyedDecodingContainer { try child(key).unkeyedContainer() }
    /// As in Foundation, a missing `super` reads as null.
    private func superDecoder(_ key: any CodingKey) throws -> any Decoder {
        try find(key) ?? node.child(.null, .key(key, node.path))
    }
    func superDecoder() throws -> any Decoder { try superDecoder(JSONCodingKey("super") as any CodingKey) }
    func superDecoder(forKey key: Key) throws -> any Decoder { try superDecoder(key as any CodingKey) }
}
private struct CBORUnkeyedDecodingContainer: UnkeyedDecodingContainer {
    let node: CBORDecoderNode
    let items: [CBOR]
    private(set) var currentIndex = 0
    init(node: CBORDecoderNode, items: [CBOR]) { self.node = node; self.items = items }
    var codingPath: [any CodingKey] { node.codingPath }
    var count: Int? { items.count }
    var isAtEnd: Bool { currentIndex >= items.count }
    private func child(_ type: Any.Type) throws -> CBORDecoderNode {
        guard !isAtEnd else {
            throw DecodingError.valueNotFound(type, .init(codingPath: CBORCodingPath.index(currentIndex, node.path).keys, debugDescription: "The array has no more items"))
        }
        return try node.child(items[currentIndex], .index(currentIndex, node.path))
    }
    mutating func decodeNil() throws -> Bool {
        guard try child(Never.self).isNil else { return false }
        currentIndex += 1; return true
    }
    /// The position moves only when decoding succeeds, so a caller can try another type.
    mutating func decode<T: Decodable>(_ type: T.Type) throws -> T { try next(type) }
    mutating func decode(_ type: Int128.Type) throws -> Int128 { try next(type) }
    mutating func decode(_ type: UInt128.Type) throws -> UInt128 { try next(type) }
    private mutating func next<T: Decodable>(_ type: T.Type) throws -> T {
        let value = try child(type).decode(type)
        currentIndex += 1; return value
    }
    mutating func nestedContainer<Nested: CodingKey>(keyedBy type: Nested.Type) throws -> KeyedDecodingContainer<Nested> {
        let container = try child(CBORMap.self).container(keyedBy: type)
        currentIndex += 1; return container
    }
    mutating func nestedUnkeyedContainer() throws -> any UnkeyedDecodingContainer {
        let container = try child([CBOR].self).unkeyedContainer()
        currentIndex += 1; return container
    }
    mutating func superDecoder() throws -> any Decoder {
        let decoder = try child((any Decoder).self)
        currentIndex += 1; return decoder
    }
}
private struct CBORSingleValueDecodingContainer: SingleValueDecodingContainer {
    let node: CBORDecoderNode
    var codingPath: [any CodingKey] { node.codingPath }
    func decodeNil() -> Bool { node.isNil }
    func decode<T: Decodable>(_ type: T.Type) throws -> T { try node.decode(type) }
    func decode(_ type: Int128.Type) throws -> Int128 { try node.decode(type) }
    func decode(_ type: UInt128.Type) throws -> UInt128 { try node.decode(type) }
}
