// SPDX-License-Identifier: Apache-2.0
import Foundation
/// An immutable native Codable decoder over exact JSON values.
///
/// Integers require exact conversion. Float and Double decode by finite rounding.
/// String dictionaries reject scalar-distinct keys that Swift equality would collapse.
public struct JSONValueDecoder: Sendable {
    /// The immutable configuration used to create each invocation.
    public let options: JSONCodingOptions
    /// Creates an immutable native decoder facade with invocation-owned mutable state.
    ///
    /// - Parameters:
    ///   - options: The value configuration used by this facade or operation.
    public init(options: JSONCodingOptions = .init()) { self.options = options }
    /// Decodes a model with native value-based Codable.
    ///
    /// Integer conversions are exact; binary floating results require finite rounding.
    /// - Returns: The caller model.
    /// - Throws: Type/conversion errors, collapsed scalar keys, caller errors, resource failure or cancellation.
    ///
    /// - Parameters:
    ///   - type: The target Swift type.
    ///   - value: The value supplied by the caller.
    public func decode<T: Decodable>(_ type: T.Type, from value: JSON) throws -> T { try decodeWithReport(type, from: value).result }
    /// Decodes a model and reports successful library-owned work.
    ///
    /// - Returns: The decoded model and counts; Sendable follows the model type.
    /// - Throws: Coding or caller errors, resource failure, or cancellation.
    ///
    /// - Parameters:
    ///   - type: The target Swift type.
    ///   - value: The value supplied by the caller.
    public func decodeWithReport<T: Decodable>(_ type: T.Type, from value: JSON) throws -> JSONOperationReport<T> {
        let meter = try JSONWorkMeter(limits: options.limits, domain: .coding)
        let state = JSONCodingState(options: options, meter: meter)
        try JSONAdmission.value(value, meter: &state.meter)
        let result = try JSONNativeDecoder(value: value, state: state, codingPath: []).decode(type)
        try state.check()
        return .init(result: result, statistics: state.meter.statistics())
    }
}
package final class JSONNativeDecoder: Decoder {
    package let value: JSON
    package let state: JSONCodingState
    /// The coding path is a parent chain (after an optional root prefix), built into
    /// an array only when read.
    private let parent: JSONNativeDecoder?
    private let pathKey: JSONEncodingPathKey
    private let rootPath: [any CodingKey]
    package let depth: Int
    package var codingPath: [any CodingKey] { path(appending: nil) }
    package var userInfo: [CodingUserInfoKey: Any] { state.bridgedUserInfo }
    package init(value: JSON, state: JSONCodingState, codingPath: [any CodingKey]) {
        self.value = value; self.state = state; parent = nil; pathKey = .root; rootPath = codingPath; depth = codingPath.count
    }
    private init(value: JSON, state: JSONCodingState, parent: JSONNativeDecoder, key: JSONEncodingPathKey) {
        self.value = value; self.state = state; self.parent = parent; pathKey = key; rootPath = []; depth = parent.depth + 1
    }
    /// The coding path of this decoder, optionally followed by a child key.
    package func path(appending child: JSONEncodingPathKey?) -> [any CodingKey] {
        var keys: [any CodingKey] = []
        if let child { Self.append(child, to: &keys) }
        var node: JSONNativeDecoder? = self, root: [any CodingKey] = []
        while let current = node { Self.append(current.pathKey, to: &keys); root = current.rootPath; node = current.parent }
        return root + keys.reversed()
    }
    private static func append(_ key: JSONEncodingPathKey, to keys: inout [any CodingKey]) {
        switch key {
        case .root: break
        case .key(let key): keys.append(key)
        case .index(let index): keys.append(JSONCodingKey(index: index))
        }
    }
    package func mismatch(_ type: Any.Type) -> DecodingError { Self.mismatch(type, path: codingPath) }
    package static func mismatch(_ type: Any.Type, path: [any CodingKey]) -> DecodingError {
        .typeMismatch(type, .init(codingPath: path, debugDescription: "JSON kind mismatch", underlyingError: JSONFailure(.typeMismatch, code: .wrongKind)))
    }
    package func container<Key: CodingKey>(keyedBy type: Key.Type) throws -> KeyedDecodingContainer<Key> {
        try state.check()
        guard case .object(let object) = value else { throw mismatch(JSONObject.self) }
        return KeyedDecodingContainer(JSONKeyedDecodingContainer<Key>(decoder: self, object: object))
    }
    package func unkeyedContainer() throws -> any UnkeyedDecodingContainer {
        try state.check()
        guard case .array(let values) = value else { throw mismatch([JSON].self) }
        return JSONUnkeyedDecodingContainer(decoder: self, values: values)
    }
    package func singleValueContainer() throws -> any SingleValueDecodingContainer { try state.check(); return JSONSingleDecodingContainer(decoder: self) }
    /// Checks the state and the depth ceiling for one child level.
    package func admitChild() throws {
        try state.check(); try state.meter.require(.maxDepth, UInt64(depth) + 1)
    }
    package func child(_ value: JSON, key: JSONEncodingPathKey) throws -> JSONNativeDecoder {
        try admitChild()
        return .init(value: value, state: state, parent: self, key: key)
    }
    package func decode<T: Decodable>(_ type: T.Type) throws -> T {
        try state.check()
        if type == JSON.self { return value as! T }
        if type == JSONNumber.self {
            guard case .number(let number) = value else { throw mismatch(type) }; return number as! T
        }
        if type == Data.self && state.options.dataStrategy == .base64 {
            guard case .string(let string) = value else { throw mismatch(type) }
            do { return try JSONBase64.decode(string,meter: &state.meter) as! T }
            catch let error as JSONFailure where error.category != .resource {
                throw DecodingError.dataCorrupted(.init(codingPath: codingPath,debugDescription: "Invalid base64",underlyingError: error))
            }
        }
        if type == Date.self && state.options.dateStrategy != .deferredToDate {
            if state.options.dateStrategy == .secondsSince1970 {
                let seconds = try JSONSingleDecodingContainer(decoder: self).decode(Double.self)
                return Date(timeIntervalSince1970: seconds) as! T
            }
            guard case .string(let string) = value else { throw mismatch(type) }
            var length = 0
            for _ in string.utf8 {
                try state.meter.work(); length += 1
                guard length <= 128 else { throw DecodingError.dataCorrupted(.init(codingPath: codingPath,debugDescription: "ISO-8601 text exceeds fixed format capacity")) }
            }
            try state.meter.checkpoint()
            let strategy = Date.ISO8601FormatStyle().year().month().day().timeZone(separator: .colon).time(includingFractionalSeconds: true)
            guard let date = try? strategy.parse(string) else { throw DecodingError.dataCorrupted(.init(codingPath: codingPath, debugDescription: "Invalid ISO-8601 date")) }
            try state.meter.checkpoint(); return date as! T
        }
        // Foundation's JSON coders treat Decimal as a JSON number and URL as its
        // absolute string; the types' own Codable forms are structural (#165).
        if type == Decimal.self {
            guard case .number(let number) = value else { throw mismatch(type) }
            do { return try number.decimalValue(policy: .rounded, meter: &state.meter) as! T }
            catch let error as JSONFailure where error.category == .conversion {
                throw DecodingError.dataCorrupted(.init(codingPath: codingPath, debugDescription: "Decimal cannot represent JSON number", underlyingError: error))
            }
        }
        if type == URL.self {
            guard case .string(let string) = value else { throw mismatch(type) }
            try state.meter.work(UInt64(string.utf8.count))
            guard let url = URL(string: string) else { throw DecodingError.dataCorrupted(.init(codingPath: codingPath, debugDescription: "Invalid URL string")) }
            return url as! T
        }
        let result = try T(from: self)
        // Dictionary's String equality normalizes canonically equivalent keys.
        // Its standard Decodable implementation is caller projection work; never
        // return a successfully decoded value after that projection lost members.
        if let projection = result as? any JSONStringDictionaryProjection,
           let count = projection.stringKeyCount, case .object(let object) = value,
           count != object.count {
            throw DecodingError.dataCorrupted(.init(codingPath: codingPath,
                debugDescription: "String dictionary cannot preserve scalar-distinct JSON keys"))
        }
        return result
    }
    package func integer<T: FixedWidthInteger>(_ type: T.Type) throws -> T {
        try Self.integer(type, from: value, state: state, path: { self.codingPath })
    }
    package func floating<T: BinaryFloatingPoint & LosslessStringConvertible>(_ type: T.Type) throws -> T {
        try Self.floating(type, from: value, state: state, path: { self.codingPath })
    }
    package static func integer<T: FixedWidthInteger>(_ type: T.Type, from value: JSON, state: JSONCodingState, path: () -> [any CodingKey]) throws -> T {
        guard case .number(let number) = value else { throw mismatch(type, path: path()) }
        do { return try number.integer(as: type, meter: &state.meter) }
        catch let error as JSONFailure where error.category == .conversion { throw DecodingError.dataCorrupted(.init(codingPath: path(), debugDescription: "Integer cannot represent JSON number", underlyingError: error)) }
    }
    package static func floating<T: BinaryFloatingPoint & LosslessStringConvertible>(_ type: T.Type, from value: JSON, state: JSONCodingState, path: () -> [any CodingKey]) throws -> T {
        guard case .number(let number) = value else { throw mismatch(type, path: path()) }
        if let fast = number.fastBinary(T.self) {
            try state.meter.work(subsystem: .numericWorkUnits); return fast.value
        }
        let text = try number.binaryConversionText(meter: &state.meter)
        try state.meter.checkpoint()
        guard let result = T(text), result.isFinite else { throw DecodingError.dataCorrupted(.init(codingPath: path(), debugDescription: "Floating-point range exceeded")) }
        try state.meter.checkpoint(); return result
    }
    /// Decodes the scalar types that need no decoder of their own; nil for any other type.
    /// Type identity is compared first, so other types pay no cast.
    package static func scalar<T: Decodable>(_ type: T.Type, from value: JSON, state: JSONCodingState, path: () -> [any CodingKey]) throws -> T? {
        let id = ObjectIdentifier(type)
        if id == ObjectIdentifier(Double.self) { return try floating(Double.self, from: value, state: state, path: path) as? T }
        if id == ObjectIdentifier(String.self) {
            guard case .string(let string) = value else { throw mismatch(type, path: path()) }
            return string as? T
        }
        if id == ObjectIdentifier(Int.self) { return try integer(Int.self, from: value, state: state, path: path) as? T }
        if id == ObjectIdentifier(Bool.self) {
            guard case .boolean(let boolean) = value else { throw mismatch(type, path: path()) }
            return boolean as? T
        }
        if id == ObjectIdentifier(Float.self) { return try floating(Float.self, from: value, state: state, path: path) as? T }
        if id == ObjectIdentifier(Int64.self) { return try integer(Int64.self, from: value, state: state, path: path) as? T }
        if id == ObjectIdentifier(UInt64.self) { return try integer(UInt64.self, from: value, state: state, path: path) as? T }
        if id == ObjectIdentifier(Int32.self) { return try integer(Int32.self, from: value, state: state, path: path) as? T }
        return nil
    }
}

private protocol JSONStringDictionaryProjection {
    var stringKeyCount: Int? { get }
}
extension Dictionary: JSONStringDictionaryProjection {
    fileprivate var stringKeyCount: Int? { Key.self == String.self ? count : nil }
}
