// SPDX-License-Identifier: Apache-2.0
import JSON
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

extension CBOR {
    /// How dates are written, and what a date may look like when read.
    ///
    /// The three built-in forms read each other's tagged dates, because tags 0 and 1 say
    /// what they hold. A number without a tag is read as a date only by ``secondsSince1970``.
    public enum DateStrategy: Sendable {
        /// Tag 1 with the seconds since 1970, as an integer when there is no fraction.
        case epochTime
        /// Tag 0 with RFC 3339 text in UTC, with milliseconds.
        case iso8601
        /// The seconds since 1970 as a number without a tag.
        case secondsSince1970
        /// Caller conversions between a date and its CBOR form.
        case custom(encode: @Sendable (Date) throws -> CBOR, decode: @Sendable (CBOR) throws -> Date)
    }

    /// Encodes `Codable` models as CBOR.
    ///
    /// `Data` becomes a byte string, `Double` and `Float` a floating-point value,
    /// `Decimal` and `JSONNumber` an exact number, `Date` a tagged time. Members are named
    /// by text, unless their coding key has an integer:
    ///
    /// ```swift
    /// struct PublicKey: Codable {
    ///     var type: Int, algorithm: Int, x: Data
    ///     enum CodingKeys: Int, CodingKey { case type = 1, algorithm = 3, x = -2 }
    /// }
    /// let bytes = try CBOR.Encoder().encode(key)     // {1: 2, 3: -7, -2: h'…'}
    /// ```
    ///
    /// A dictionary with `String` keys always has text keys, and one with `Int` keys
    /// integer keys. A `[UInt8]` is an array of integers; use `Data` for a byte string.
    public struct Encoder: Sendable {
        /// Finite capacities and work quotas for each call.
        public var limits: JSONLimits
        /// Whether to write the deterministic encoding, see ``CBORWritingOptions/isDeterministic``.
        public var isDeterministic: Bool
        /// How dates are written.
        public var dateEncodingStrategy: DateStrategy = .epochTime
        /// How names of model members become text keys; integer keys are not changed.
        public var keyEncodingStrategy: JSONCodingOptions.KeyStrategy = .useDefaultKeys
        /// Caller context for Codable callbacks; values must be Sendable.
        public var userInfo: [CodingUserInfoKey: any Sendable] = [:]
        /// Creates an encoder.
        ///
        /// - Parameters:
        ///   - limits: Finite capacities and work quotas for each call.
        ///   - isDeterministic: Whether to write the deterministic encoding.
        public init(limits: JSONLimits = .balanced, isDeterministic: Bool = false) {
            self.limits = limits; self.isDeterministic = isDeterministic
        }
        private func state() throws -> CBORCodingState {
            CBORCodingState(dates: dateEncodingStrategy, keys: keyEncodingStrategy, userInfo: userInfo,
                            meter: try JSONWorkMeter(limits: limits, domain: .cbor))
        }
        /// Encodes a model as bytes.
        ///
        /// - Parameter value: The model.
        /// - Returns: The encoded data item.
        /// - Throws: `EncodingError` for values without a CBOR form, `JSONFailure` for an
        ///   exceeded limit or cancellation, and errors of the model.
        public func encode<T: Encodable>(_ value: T) throws -> Data {
            let state = try state()
            let item = try CBOREncoderNode.item(value, state: state)
            return Data(try CBORWriter.bytes(item, deterministic: isDeterministic, admitted: true, meter: &state.meter))
        }
        /// Encodes a model as a data item in memory.
        ///
        /// - Parameter value: The model.
        /// - Returns: The data item.
        /// - Throws: `EncodingError` for values without a CBOR form, `JSONFailure` for an
        ///   exceeded limit or cancellation, and errors of the model.
        public func encodeValue<T: Encodable>(_ value: T) throws -> CBOR {
            try CBOREncoderNode.item(value, state: state())
        }
    }

    /// Decodes `Codable` models from CBOR.
    ///
    /// Models find their members as ``Encoder`` writes them. Integers must fit their type
    /// exactly, whatever number form the data uses; `Double`, `Float` and `Decimal` round to
    /// the nearest value. `null` and `undefined` both read as `nil`. Tags without a
    /// meaning for the requested type are a type mismatch: read them as `CBOR`.
    public struct Decoder: Sendable {
        /// Finite capacities and work quotas for each call.
        public var limits: JSONLimits
        /// Whether any encoding but the deterministic one is an error, see
        /// ``CBORParsingOptions/requiresDeterministicEncoding``.
        public var requiresDeterministicEncoding: Bool
        /// How dates are read.
        public var dateDecodingStrategy: DateStrategy = .epochTime
        /// How names of model members become text keys; integer keys are not changed.
        public var keyDecodingStrategy: JSONCodingOptions.KeyStrategy = .useDefaultKeys
        /// Caller context for Codable callbacks; values must be Sendable.
        public var userInfo: [CodingUserInfoKey: any Sendable] = [:]
        /// Creates a decoder.
        ///
        /// - Parameters:
        ///   - limits: Finite capacities and work quotas for each call.
        ///   - requiresDeterministicEncoding: Whether any other encoding is an error.
        public init(limits: JSONLimits = .balanced, requiresDeterministicEncoding: Bool = false) {
            self.limits = limits; self.requiresDeterministicEncoding = requiresDeterministicEncoding
        }
        private func state() throws -> CBORCodingState {
            CBORCodingState(dates: dateDecodingStrategy, keys: keyDecodingStrategy, userInfo: userInfo,
                            meter: try JSONWorkMeter(limits: limits, domain: .cbor))
        }
        /// Decodes a model from the bytes of one data item.
        ///
        /// - Parameters:
        ///   - type: The model type.
        ///   - bytes: The encoded item, such as `Data`, `[UInt8]` or an `ArraySlice`.
        /// - Returns: The decoded model.
        /// - Throws: `JSONFailure` for malformed input, an exceeded limit or cancellation,
        ///   `DecodingError` for model mismatches, and errors of the model.
        public func decode<T: Decodable>(_ type: T.Type, from bytes: some Collection<UInt8>) throws -> T {
            let state = try state()
            let item = try CBORParser.parse(bytes, deterministic: requiresDeterministicEncoding, meter: &state.meter)
            return try CBORDecoderNode(item, state: state).decode(type)
        }
        /// Decodes a model from a data item in memory.
        ///
        /// - Parameters:
        ///   - type: The model type.
        ///   - value: The data item.
        /// - Returns: The decoded model.
        /// - Throws: `DecodingError` for model mismatches, `JSONFailure` for an exceeded
        ///   limit or cancellation, and errors of the model.
        public func decode<T: Decodable>(_ type: T.Type, from value: CBOR) throws -> T {
            try CBORDecoderNode(value, state: state()).decode(type)
        }
    }
}

/// The state of one encode or decode call, which owns it alone.
final class CBORCodingState {
    var meter: JSONWorkMeter
    let dates: CBOR.DateStrategy
    let userInfo: [CodingUserInfoKey: Any]
    private let names: JSONCodingOptions
    /// The first failure of a container call that cannot throw.
    private var failure: (any Error)?

    init(dates: CBOR.DateStrategy, keys: JSONCodingOptions.KeyStrategy, userInfo: [CodingUserInfoKey: any Sendable], meter: consuming JSONWorkMeter) {
        self.dates = dates; self.userInfo = userInfo; self.meter = meter
        var names = JSONCodingOptions()
        names.keyStrategy = keys
        self.names = names
    }
    /// Whether a type is one of the standard library's integers, which have a CBOR form of
    /// their own. An integer type of a client keeps its own `Codable` implementation.
    static func isStandardInteger(_ type: Any.Type) -> Bool { standardIntegers.contains(ObjectIdentifier(type)) }
    private static let standardIntegers: Set<ObjectIdentifier> = [
        .init(Int.self), .init(Int8.self), .init(Int16.self), .init(Int32.self), .init(Int64.self), .init(Int128.self),
        .init(UInt.self), .init(UInt8.self), .init(UInt16.self), .init(UInt32.self), .init(UInt64.self), .init(UInt128.self)
    ]
    func latch(_ action: () throws -> Void) { do { try action() } catch { if failure == nil { failure = error } } }
    func check() throws {
        if let failure { throw failure }
        try meter.work()
    }
    /// The map key for a coding key: its integer when it has one, else its name.
    /// `String` dictionaries use `JSONVerbatimKey`, because the standard library's own
    /// key gives an integer for text such as `"1"`.
    func mapKey(_ key: any CodingKey) throws -> CBOR {
        if key is JSONVerbatimKey { return .text(key.stringValue) }
        if let integer = key.intValue { return .integer(CBORInteger(integer)) }
        return .text(try names.jsonName(key.stringValue, meter: &meter))
    }
    /// The coding key for a map key, or nil when `Key` has none for it.
    func codingKey<Key: CodingKey>(_ key: CBOR, as type: Key.Type) -> Key? {
        switch key {
        case .integer(let integer): return Int(exactly: integer).flatMap(Key.init(intValue:))
        case .text(let text):
            if type == JSONVerbatimKey.self { return Key(stringValue: text) }
            var name = text
            latch { name = try names.modelName(text, meter: &meter) }
            // A key that is an integer stands for the integer key, not for this text.
            guard let found = Key(stringValue: name), found.intValue == nil else { return nil }
            return found
        default: return nil
        }
    }
}

/// A coding path as a chain, built into an array only for an error or on request.
indirect enum CBORCodingPath {
    case root, key(any CodingKey, CBORCodingPath), index(Int, CBORCodingPath)
    var keys: [any CodingKey] {
        var keys: [any CodingKey] = [], path = self
        while true {
            switch path {
            case .root: return keys.reversed()
            case .key(let key, let parent): keys.append(key); path = parent
            case .index(let index, let parent): keys.append(JSONCodingKey(index: index)); path = parent
            }
        }
    }
}

extension CBOR: Codable {
    /// Decodes through the supplied decoder.
    ///
    /// `CBOR.Decoder` gives the item unchanged. With other decoders the value is read as
    /// `JSON` and converted, so it holds what that format can express.
    ///
    /// - Parameter decoder: The supplied decoder.
    /// - Throws: The supplied decoder's errors.
    public init(from decoder: any Swift.Decoder) throws {
        if let node = decoder as? CBORDecoderNode { self = node.item; return }
        self = try CBOR(try JSON(from: decoder))
    }
    /// Encodes through the supplied encoder.
    ///
    /// `CBOR.Encoder` writes the item unchanged. With other encoders the item is converted
    /// to `JSON` first, which fails for byte strings, most tags and other values without a
    /// JSON form.
    ///
    /// - Parameter encoder: The supplied encoder.
    /// - Throws: The supplied encoder's errors, or `EncodingError` for an item without a JSON form.
    public func encode(to encoder: any Swift.Encoder) throws {
        if let node = encoder as? CBOREncoderNode { try node.set(self); return }
        let json: JSON
        do { json = try JSON(self) }
        catch let error as JSONAccessFailure {
            throw EncodingError.invalidValue(self, .init(codingPath: encoder.codingPath,
                debugDescription: "This CBOR value has no JSON form", underlyingError: error))
        }
        try json.encode(to: encoder)
    }
}
