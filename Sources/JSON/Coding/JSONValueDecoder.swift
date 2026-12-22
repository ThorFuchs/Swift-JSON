// SPDX-License-Identifier: Apache-2.0
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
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
    public func decode<T: Decodable>(_ type: T.Type, from value: JSON) throws -> T { try decodeReport(type, from: value).result }
    /// Decodes a model and reports successful library-owned work.
    ///
    /// - Returns: The decoded model and counts; Sendable follows the model type.
    /// - Throws: Coding or caller errors, resource failure, or cancellation.
    ///
    /// - Parameters:
    ///   - type: The target Swift type.
    ///   - value: The value supplied by the caller.
    ///   - statistics: Receives the charged counts when the operation succeeds; unchanged on failure.
    public func decode<T: Decodable>(_ type: T.Type, from value: JSON, statistics: inout JSONOperationStatistics) throws -> T {
        let report = try decodeReport(type, from: value)
        statistics = report.statistics
        return report.result
    }
    /// Decodes a model and reports successful library-owned work.
    ///
    /// - Returns: The decoded model and counts; Sendable follows the model type.
    /// - Throws: Coding or caller errors, resource failure, or cancellation.
    ///
    /// - Parameters:
    ///   - type: The target Swift type.
    ///   - value: The value supplied by the caller.
    package func decodeReport<T: Decodable>(_ type: T.Type, from value: JSON) throws -> JSONOperationReport<T> {
        let meter = try JSONWorkMeter(limits: options.limits, domain: .coding)
        let state = JSONCodingState(options: options, meter: meter)
        try JSONAdmission.value(value, meter: &state.meter)
        let result = try JSONNativeDecoder(value: value, state: state, codingPath: []).decode(type)
        try state.check()
        return .init(result: result, statistics: state.meter.statistics())
    }
}
/// A decoder over one entry of a `JSONTape`. Decoding from bytes parses straight
/// into a tape; decoding from a `JSON` value first lays the value out as one.
package final class JSONNativeDecoder: Decoder {
    package let tape: JSONTape
    package let node: Int
    package let state: JSONCodingState
    /// The coding path is a parent chain (after an optional root prefix), built into
    /// an array only when read.
    private let parent: JSONNativeDecoder?
    private let pathKey: JSONEncodingPathKey
    private let rootPath: [any CodingKey]
    package let depth: Int
    /// Where the keyed container's next member search starts (see `find`). The decoder
    /// is invocation-confined like the coding state; this is its one unchecked property.
    @exclusivity(unchecked) private var storedMemberHint = 0
    package var memberHint: Int {
        _read { yield unsafe storedMemberHint }
        _modify { yield unsafe &storedMemberHint }
    }
    /// The hash index of this decoder's object, built on the first lookup that the
    /// member hint does not answer (objects with more than 16 members only).
    @exclusivity(unchecked) private var storedMemberIndex: JSONTapeMemberIndex?
    package var memberIndex: JSONTapeMemberIndex? {
        _read { yield unsafe storedMemberIndex }
        _modify { yield unsafe &storedMemberIndex }
    }
    package var codingPath: [any CodingKey] { path(appending: nil) }
    package var userInfo: [CodingUserInfoKey: Any] { state.bridgedUserInfo }
    package convenience init(value: JSON, state: JSONCodingState, codingPath: [any CodingKey]) {
        self.init(tape: JSONTape(value: value), state: state, codingPath: codingPath)
    }
    package init(tape: JSONTape, state: JSONCodingState, codingPath: [any CodingKey]) {
        self.tape = tape; node = 0; self.state = state; parent = nil; pathKey = .root; rootPath = codingPath; depth = codingPath.count
    }
    private init(node: Int, parent: JSONNativeDecoder, key: JSONEncodingPathKey) {
        tape = parent.tape; self.node = node; state = parent.state; self.parent = parent; pathKey = key; rootPath = []; depth = parent.depth + 1
    }
    /// The `JSON` value of this decoder's subtree.
    package func value() throws -> JSON {
        var meter = try JSONWorkMeter(limits: state.meter.limits, domain: .coding)
        return try tape.value(at: node, meter: &meter)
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
        guard tape.kind(node) == .object else { throw mismatch(JSONObject.self) }
        return KeyedDecodingContainer(JSONKeyedDecodingContainer<Key>(decoder: self))
    }
    package func unkeyedContainer() throws -> any UnkeyedDecodingContainer {
        try state.check()
        guard tape.kind(node) == .array else { throw mismatch([JSON].self) }
        return JSONUnkeyedDecodingContainer(decoder: self)
    }
    package func singleValueContainer() throws -> any SingleValueDecodingContainer { try state.check(); return JSONSingleDecodingContainer(decoder: self) }
    /// Checks the state (unless the calling container call just did) and the depth
    /// ceiling for one child level.
    package func admitChild(checked: Bool = false) throws {
        if !checked { try state.check() }
        try state.meter.require(.maxDepth, UInt64(depth) + 1)
    }
    /// A child decoder; `admitted` when the caller already ran `admitChild` for it.
    package func child(_ node: Int, key: JSONEncodingPathKey, admitted: Bool = false) throws -> JSONNativeDecoder {
        if !admitted { try admitChild() }
        return .init(node: node, parent: self, key: key)
    }
    /// Decodes this decoder's value; `checked` when the container call that created
    /// this decoder already checked the state (one check per Codable call).
    package func decode<T: Decodable>(_ type: T.Type, checked: Bool = false) throws -> T {
        if !checked { try state.check() }
        if type == JSON.self { return try value() as! T }
        if type == JSONNumber.self {
            guard tape.isNumber(node) else { throw mismatch(type) }; return tape.number(node) as! T
        }
        if type == Data.self, let data = try decodeData() { return data as! T }
        if type == Date.self, let date = try decodeDate() { return date as! T }
        // Foundation's JSON coders treat Decimal as a JSON number and URL as its
        // absolute string; the types' own Codable forms are structural (#165).
        if type == Decimal.self {
            guard tape.isNumber(node) else { throw mismatch(type) }
            do { return try tape.number(node).decimalValue(policy: .rounded, meter: &state.meter) as! T }
            catch let error as JSONFailure where error.category == .conversion {
                throw DecodingError.dataCorrupted(.init(codingPath: codingPath, debugDescription: "Decimal cannot represent JSON number", underlyingError: error))
            }
        }
        if type == URL.self {
            guard tape.isString(node) else { throw mismatch(type) }
            let string = tape.string(node)
            try state.meter.work(UInt64(string.utf8.count))
            guard let url = URL(string: string) else { throw DecodingError.dataCorrupted(.init(codingPath: codingPath, debugDescription: "Invalid URL string")) }
            return url as! T
        }
        let result: T
        if !state.plainKeys, let verbatim = T.self as? any JSONVerbatimKeyedDecodable.Type {
            result = try verbatim.decodeVerbatimKeys(from: self) as! T
        } else {
            result = try T(from: self)
        }
        // Dictionary's String equality normalizes canonically equivalent keys.
        // Its standard Decodable implementation is caller projection work; never
        // return a successfully decoded value after that projection lost members.
        if tape.kind(node) == .object, let projection = result as? any JSONStringDictionaryProjection,
           let count = projection.stringKeyCount, count != tape.count(node) {
            throw DecodingError.dataCorrupted(.init(codingPath: codingPath,
                debugDescription: "String dictionary cannot preserve scalar-distinct JSON keys"))
        }
        return result
    }
    /// `Data` under the configured strategy; nil for the type's own Codable form.
    private func decodeData() throws -> Data? {
        switch state.options.dataStrategy {
        case .deferredToData: return nil
        case .custom(_, let decode): return try decode(value())
        case .base64:
            guard tape.isString(node) else { throw mismatch(Data.self) }
            do { return try JSONBase64.decode(tape.string(node), meter: &state.meter) }
            catch let error as JSONFailure where error.category != .resource {
                throw DecodingError.dataCorrupted(.init(codingPath: codingPath,debugDescription: "Invalid base64",underlyingError: error))
            }
        }
    }
    /// `Date` under the configured strategy; nil for the type's own Codable form.
    private func decodeDate() throws -> Date? {
        switch state.options.dateStrategy {
        case .deferredToDate: return nil
        case .custom(_, let decode): return try decode(value())
        case .secondsSince1970:
            return Date(timeIntervalSince1970: try JSONSingleDecodingContainer(decoder: self).decode(Double.self))
        case .millisecondsSince1970:
            return Date(timeIntervalSince1970: try JSONSingleDecodingContainer(decoder: self).decode(Double.self) / 1000)
        case .iso8601:
            guard tape.isString(node) else { throw mismatch(Date.self) }
            let string = tape.string(node)
            var length = 0
            for _ in string.utf8 {
                try state.meter.work(); length += 1
                guard length <= 128 else { throw DecodingError.dataCorrupted(.init(codingPath: codingPath,debugDescription: "ISO-8601 text exceeds fixed format capacity")) }
            }
            try state.meter.checkpoint()
            let strategy = Date.ISO8601FormatStyle().year().month().day().timeZone(separator: .colon).time(includingFractionalSeconds: true)
            guard let date = try? strategy.parse(string) else { throw DecodingError.dataCorrupted(.init(codingPath: codingPath, debugDescription: "Invalid ISO-8601 date")) }
            try state.meter.checkpoint(); return date
        }
    }
    package func integer<T: FixedWidthInteger>(_ type: T.Type) throws -> T {
        try Self.integer(type, at: node, tape: tape, state: state, path: { self.codingPath })
    }
    package func floating<T: BinaryFloatingPoint & LosslessStringConvertible>(_ type: T.Type) throws -> T {
        try Self.floating(type, at: node, tape: tape, state: state, path: { self.codingPath })
    }
    /// The number at `index`; short numbers without their spelling, which no conversion reads.
    @inline(__always) private static func conversionNumber(at index: Int, tape: JSONTape) -> JSONNumber {
        if let small = tape.small(index) { return JSONNumber(small: small) }
        return tape.number(index)
    }
    package static func integer<T: FixedWidthInteger>(_ type: T.Type, at index: Int, tape: JSONTape, state: JSONCodingState, path: () -> [any CodingKey]) throws -> T {
        guard tape.isNumber(index) else { throw mismatch(type, path: path()) }
        do { return try conversionNumber(at: index, tape: tape).integer(as: type, meter: &state.meter) }
        catch let error as JSONFailure where error.category == .conversion { throw DecodingError.dataCorrupted(.init(codingPath: path(), debugDescription: "Integer cannot represent JSON number", underlyingError: error)) }
    }
    package static func floating<T: BinaryFloatingPoint & LosslessStringConvertible>(_ type: T.Type, at index: Int, tape: JSONTape, state: JSONCodingState, path: () -> [any CodingKey]) throws -> T {
        guard tape.isNumber(index) else {
            if tape.isString(index), let value = state.options.nonFiniteValue(tape.string(index), as: T.self) { return value }
            throw mismatch(type, path: path())
        }
        let number = conversionNumber(at: index, tape: tape)
        if let fast = number.fastBinary(T.self) {
            try state.meter.work(subsystem: .numericWorkUnits)
            // `-0` and `-0.0` decode to negative zero, as Foundation's JSONDecoder does.
            if fast.value == 0 && tape.hasMinusSign(index) { return -fast.value.magnitude }
            return fast.value
        }
        let text = try number.binaryConversionText(meter: &state.meter)
        try state.meter.checkpoint()
        guard let result = T(text), result.isFinite else { throw DecodingError.dataCorrupted(.init(codingPath: path(), debugDescription: "Floating-point range exceeded")) }
        try state.meter.checkpoint()
        return result == 0 && tape.hasMinusSign(index) ? -result.magnitude : result
    }
    /// Decodes the scalar types that need no decoder of their own; nil for any other type.
    /// Type identity is compared first, so other types pay no cast.
    package static func scalar<T: Decodable>(_ type: T.Type, at index: Int, tape: JSONTape, state: JSONCodingState, path: () -> [any CodingKey]) throws -> T? {
        let id = ObjectIdentifier(type)
        if id == ObjectIdentifier(Double.self) { return try floating(Double.self, at: index, tape: tape, state: state, path: path) as? T }
        if id == ObjectIdentifier(String.self) {
            guard tape.isString(index) else { throw mismatch(type, path: path()) }
            return tape.string(index) as? T
        }
        if id == ObjectIdentifier(Int.self) { return try integer(Int.self, at: index, tape: tape, state: state, path: path) as? T }
        if id == ObjectIdentifier(Bool.self) {
            switch tape.kind(index) {
            case .true: return true as? T
            case .false: return false as? T
            default: throw mismatch(type, path: path())
            }
        }
        if id == ObjectIdentifier(Float.self) { return try floating(Float.self, at: index, tape: tape, state: state, path: path) as? T }
        if id == ObjectIdentifier(Int64.self) { return try integer(Int64.self, at: index, tape: tape, state: state, path: path) as? T }
        if id == ObjectIdentifier(UInt64.self) { return try integer(UInt64.self, at: index, tape: tape, state: state, path: path) as? T }
        if id == ObjectIdentifier(Int32.self) { return try integer(Int32.self, at: index, tape: tape, state: state, path: path) as? T }
        if id == ObjectIdentifier(UInt32.self) { return try integer(UInt32.self, at: index, tape: tape, state: state, path: path) as? T }
        if id == ObjectIdentifier(UInt.self) { return try integer(UInt.self, at: index, tape: tape, state: state, path: path) as? T }
        if id == ObjectIdentifier(UInt8.self) { return try integer(UInt8.self, at: index, tape: tape, state: state, path: path) as? T }
        if id == ObjectIdentifier(UInt16.self) { return try integer(UInt16.self, at: index, tape: tape, state: state, path: path) as? T }
        if id == ObjectIdentifier(Int16.self) { return try integer(Int16.self, at: index, tape: tape, state: state, path: path) as? T }
        if id == ObjectIdentifier(Int8.self) { return try integer(Int8.self, at: index, tape: tape, state: state, path: path) as? T }
        return nil
    }
}

private protocol JSONStringDictionaryProjection {
    var stringKeyCount: Int? { get }
}
extension Dictionary: JSONStringDictionaryProjection {
    fileprivate var stringKeyCount: Int? { Key.self == String.self ? count : nil }
}
