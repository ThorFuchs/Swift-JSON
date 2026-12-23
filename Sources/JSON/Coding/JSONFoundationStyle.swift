// SPDX-License-Identifier: Apache-2.0
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
extension JSON {
    /// Decodes models from JSON bytes, configured like Foundation's `JSONDecoder`.
    ///
    /// Moving from Foundation usually means replacing `JSONDecoder()` with
    /// `JSON.Decoder()`; the strategy properties keep their names. Numbers are
    /// converted exactly, the input is checked against finite `limits`, and models
    /// that are also `JSONDecodable` (for example through `@JSONCodable`) take the
    /// faster direct path.
    ///
    /// ```swift
    /// var decoder = JSON.Decoder()
    /// decoder.keyDecodingStrategy = .convertFromSnakeCase
    /// decoder.dateDecodingStrategy = .iso8601
    /// let user = try decoder.decode(User.self, from: bytes)
    /// ```
    public struct Decoder: Sendable {
        /// The shared coding strategies and limits; the properties below edit them.
        public var coding: JSONCodingOptions
        /// Strict RFC 8259 input, or JSON with comments.
        public var syntax: JSONSyntax
        /// Requirements beyond the grammar, such as ``JSONInteroperability/iJSON``; none by default.
        public var interoperability: JSONInteroperability = .unrestricted
        /// Creates a decoder.
        ///
        /// - Parameters:
        ///   - coding: The coding strategies and limits.
        ///   - syntax: The accepted input syntax.
        public init(coding: JSONCodingOptions = .init(), syntax: JSONSyntax = .strict) {
            self.coding = coding; self.syntax = syntax
        }
        /// Finite capacities and work quotas for each call.
        public var limits: JSONLimits {
            get { coding.limits }
            set { coding.limits = newValue }
        }
        /// How dates are read.
        public var dateDecodingStrategy: JSONCodingOptions.DateStrategy {
            get { coding.dateStrategy }
            set { coding.dateStrategy = newValue }
        }
        /// How `Data` is read.
        public var dataDecodingStrategy: JSONCodingOptions.DataStrategy {
            get { coding.dataStrategy }
            set { coding.dataStrategy = newValue }
        }
        /// How JSON member names map to Codable member names.
        public var keyDecodingStrategy: JSONCodingOptions.KeyStrategy {
            get { coding.keyStrategy }
            set { coding.keyStrategy = newValue }
        }
        /// Which strings stand for infinities and NaN.
        public var nonConformingFloatDecodingStrategy: JSONCodingOptions.NonFiniteFloatStrategy {
            get { coding.nonFiniteFloats }
            set { coding.nonFiniteFloats = newValue }
        }
        /// What `JSONDecodable` models do with members they do not know.
        public var unknownMembers: JSONCodingOptions.UnknownMemberPolicy {
            get { coding.unknownMembers }
            set { coding.unknownMembers = newValue }
        }
        /// Caller context for Codable callbacks; values must be Sendable.
        public var userInfo: [CodingUserInfoKey: any Sendable] {
            get { coding.userInfo }
            set { coding.userInfo = newValue }
        }
        private var parser: JSONParser { JSONParser(options: .init(limits: coding.limits, syntax: syntax, interoperability: interoperability)) }
        /// Decodes a Codable model.
        ///
        /// - Parameters:
        ///   - type: The model type.
        ///   - bytes: UTF-8 JSON bytes, such as `Data`, `[UInt8]` or an `ArraySlice`.
        /// - Returns: The decoded model.
        /// - Throws: `JSONFailure` for malformed input or exceeded limits, `DecodingError` for model mismatches.
        public func decode<T: Decodable>(_ type: T.Type, from bytes: some Collection<UInt8>) throws -> T {
            try parser.decode(type, from: bytes, coding: coding)
        }
        /// Decodes a model on the direct path.
        ///
        /// - Parameters:
        ///   - type: The model type.
        ///   - bytes: UTF-8 JSON bytes, such as `Data`, `[UInt8]` or an `ArraySlice`.
        /// - Returns: The decoded model.
        /// - Throws: `JSONFailure` for malformed input or exceeded limits, `DecodingError` for model mismatches.
        public func decode<T: JSONDecodable>(_ type: T.Type, from bytes: some Collection<UInt8>) throws -> T {
            try parser.decode(type, from: bytes, coding: coding)
        }
        /// Decodes a model that is both `Decodable` and `JSONDecodable`.
        ///
        /// It takes the direct path unless a key strategy is set: direct models spell
        /// their JSON names at compile time, so a key strategy needs the Codable path.
        ///
        /// - Parameters:
        ///   - type: The model type.
        ///   - bytes: UTF-8 JSON bytes, such as `Data`, `[UInt8]` or an `ArraySlice`.
        /// - Returns: The decoded model.
        /// - Throws: `JSONFailure` for malformed input or exceeded limits, `DecodingError` for model mismatches.
        public func decode<T: Decodable & JSONDecodable>(_ type: T.Type, from bytes: some Collection<UInt8>) throws -> T {
            if coding.usesDefaultKeys { return try parser.decode(type, from: bytes, coding: coding) }
            return try codable(type, from: bytes)
        }
        private func codable<T: Decodable>(_ type: T.Type, from bytes: some Collection<UInt8>) throws -> T {
            try parser.decode(type, from: bytes, coding: coding)
        }
        /// Decodes a Codable model from a JSON value already in memory.
        ///
        /// - Parameters:
        ///   - type: The model type.
        ///   - value: The JSON value.
        /// - Returns: The decoded model.
        /// - Throws: `DecodingError` for model mismatches, `JSONFailure` for exceeded limits.
        public func decode<T: Decodable>(_ type: T.Type, from value: JSON) throws -> T {
            try value.decode(type, coding: coding)
        }
    }
    /// Encodes models as JSON bytes, configured like Foundation's `JSONEncoder`.
    ///
    /// Moving from Foundation usually means replacing `JSONEncoder()` with
    /// `JSON.Encoder()`. Doubles are written with their shortest round-trip digits,
    /// slashes are never escaped, and models that are also `JSONEncodable` take
    /// the faster direct path.
    ///
    /// ```swift
    /// var encoder = JSON.Encoder()
    /// encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    /// encoder.keyEncodingStrategy = .convertToSnakeCase
    /// let data = try encoder.encode(user)
    /// ```
    public struct Encoder: Sendable {
        /// Layout choices with Foundation's names.
        public struct OutputFormatting: OptionSet, Sendable {
            /// The raw bits of the set.
            public let rawValue: UInt
            /// Creates a set from its raw bits.
            ///
            /// - Parameter rawValue: The raw bits.
            public init(rawValue: UInt) { self.rawValue = rawValue }
            /// Two-space indentation with one member or element per line.
            public static let prettyPrinted = OutputFormatting(rawValue: 1 << 0)
            /// Members in ascending Unicode scalar order of their names.
            public static let sortedKeys = OutputFormatting(rawValue: 1 << 1)
            /// Accepted for source compatibility; slashes are never escaped.
            public static let withoutEscapingSlashes = OutputFormatting(rawValue: 1 << 2)
        }
        /// The shared coding strategies and limits; the strategy properties below edit them.
        public var coding: JSONCodingOptions
        /// Layout of the written text.
        public var outputFormatting: OutputFormatting
        /// Requirements on the written values, such as ``JSONInteroperability/iJSON``; none by default.
        public var interoperability: JSONInteroperability = .unrestricted
        /// Creates an encoder.
        ///
        /// - Parameters:
        ///   - coding: The coding strategies and limits.
        ///   - outputFormatting: Layout of the written text.
        public init(coding: JSONCodingOptions = .init(), outputFormatting: OutputFormatting = []) {
            self.coding = coding; self.outputFormatting = outputFormatting
        }
        /// Finite capacities and work quotas for each call.
        public var limits: JSONLimits {
            get { coding.limits }
            set { coding.limits = newValue }
        }
        /// How dates are written.
        public var dateEncodingStrategy: JSONCodingOptions.DateStrategy {
            get { coding.dateStrategy }
            set { coding.dateStrategy = newValue }
        }
        /// How `Data` is written.
        public var dataEncodingStrategy: JSONCodingOptions.DataStrategy {
            get { coding.dataStrategy }
            set { coding.dataStrategy = newValue }
        }
        /// How Codable member names map to JSON member names.
        public var keyEncodingStrategy: JSONCodingOptions.KeyStrategy {
            get { coding.keyStrategy }
            set { coding.keyStrategy = newValue }
        }
        /// Which strings infinities and NaN are written as, if any.
        public var nonConformingFloatEncodingStrategy: JSONCodingOptions.NonFiniteFloatStrategy {
            get { coding.nonFiniteFloats }
            set { coding.nonFiniteFloats = newValue }
        }
        /// Caller context for Codable callbacks; values must be Sendable.
        public var userInfo: [CodingUserInfoKey: any Sendable] {
            get { coding.userInfo }
            set { coding.userInfo = newValue }
        }
        private var writer: JSONWriter {
            JSONWriter(options: .init(limits: coding.limits,
                                      indentation: outputFormatting.contains(.prettyPrinted) ? 2 : nil,
                                      keyOrder: outputFormatting.contains(.sortedKeys) ? .scalar : .insertion,
                                      interoperability: interoperability))
        }
        /// Encodes a Codable model.
        ///
        /// - Parameter value: The model.
        /// - Returns: UTF-8 JSON bytes.
        /// - Throws: `EncodingError` for values JSON cannot hold, `JSONFailure` for exceeded limits.
        public func encode<T: Encodable>(_ value: T) throws -> Data {
            try writer.encode(value, coding: coding)
        }
        /// Encodes a model on the direct path.
        ///
        /// - Parameter value: The model.
        /// - Returns: UTF-8 JSON bytes.
        /// - Throws: `EncodingError` for values JSON cannot hold, `JSONFailure` for exceeded limits.
        public func encode<T: JSONEncodable>(_ value: T) throws -> Data {
            try writer.encode(value, coding: coding)
        }
        /// Encodes a model that is both `Encodable` and `JSONEncodable`.
        ///
        /// It takes the direct path unless a key strategy is set: direct models spell
        /// their JSON names at compile time, so a key strategy needs the Codable path.
        ///
        /// - Parameter value: The model.
        /// - Returns: UTF-8 JSON bytes.
        /// - Throws: `EncodingError` for values JSON cannot hold, `JSONFailure` for exceeded limits.
        public func encode<T: Encodable & JSONEncodable>(_ value: T) throws -> Data {
            if coding.usesDefaultKeys { return try writer.encode(value, coding: coding) }
            return try codable(value)
        }
        private func codable<T: Encodable>(_ value: T) throws -> Data { try writer.encode(value, coding: coding) }
        /// Encodes a Codable model and appends it to a byte buffer, such as a response body.
        ///
        /// An empty buffer takes the bytes without a copy; the buffer is unchanged on failure.
        ///
        /// - Parameters:
        ///   - value: The model.
        ///   - buffer: The bytes to append to.
        /// - Throws: `EncodingError` for values JSON cannot hold, `JSONFailure` for exceeded limits.
        public func encode<T: Encodable>(_ value: T, into buffer: inout [UInt8]) throws {
            try writer.encode(value, into: &buffer, coding: coding)
        }
        /// Encodes a model on the direct path and appends it to a byte buffer.
        ///
        /// - Parameters:
        ///   - value: The model.
        ///   - buffer: The bytes to append to.
        /// - Throws: `EncodingError` for values JSON cannot hold, `JSONFailure` for exceeded limits.
        public func encode<T: JSONEncodable>(_ value: T, into buffer: inout [UInt8]) throws {
            try writer.encode(value, into: &buffer, coding: coding)
        }
        /// Encodes a model that is both `Encodable` and `JSONEncodable` and appends it to a byte buffer.
        ///
        /// It takes the direct path unless a key strategy is set.
        ///
        /// - Parameters:
        ///   - value: The model.
        ///   - buffer: The bytes to append to.
        /// - Throws: `EncodingError` for values JSON cannot hold, `JSONFailure` for exceeded limits.
        public func encode<T: Encodable & JSONEncodable>(_ value: T, into buffer: inout [UInt8]) throws {
            if coding.usesDefaultKeys { try writer.encode(value, into: &buffer, coding: coding) }
            else { try codable(value, into: &buffer) }
        }
        private func codable<T: Encodable>(_ value: T, into buffer: inout [UInt8]) throws {
            try writer.encode(value, into: &buffer, coding: coding)
        }
        /// Encodes a Codable model as a JSON value in memory.
        ///
        /// - Parameter value: The model.
        /// - Returns: The JSON value.
        /// - Throws: `EncodingError` for values JSON cannot hold, `JSONFailure` for exceeded limits.
        public func encodeValue<T: Encodable>(_ value: T) throws -> JSON {
            try JSONValueEncoder(options: coding).encode(value)
        }
    }
    /// Decodes a model from JSON bytes with default strategies.
    ///
    /// `try JSON.decode(User.self, from: bytes)` is `JSON.Decoder().decode(User.self, from: bytes)`.
    ///
    /// - Parameters:
    ///   - type: The model type.
    ///   - bytes: UTF-8 JSON bytes, such as `Data`, `[UInt8]` or an `ArraySlice`.
    ///   - coding: The coding strategies and limits.
    /// - Returns: The decoded model.
    /// - Throws: `JSONFailure` for malformed input or exceeded limits, `DecodingError` for model mismatches.
    public static func decode<T: Decodable>(_ type: T.Type, from bytes: some Collection<UInt8>, coding: JSONCodingOptions = .init()) throws -> T {
        try Decoder(coding: coding).decode(type, from: bytes)
    }
    /// Decodes a model on the direct path with default strategies.
    ///
    /// - Parameters:
    ///   - type: The model type.
    ///   - bytes: UTF-8 JSON bytes, such as `Data`, `[UInt8]` or an `ArraySlice`.
    ///   - coding: The coding strategies and limits.
    /// - Returns: The decoded model.
    /// - Throws: `JSONFailure` for malformed input or exceeded limits, `DecodingError` for model mismatches.
    public static func decode<T: JSONDecodable>(_ type: T.Type, from bytes: some Collection<UInt8>, coding: JSONCodingOptions = .init()) throws -> T {
        try Decoder(coding: coding).decode(type, from: bytes)
    }
    /// Decodes a model that is both `Decodable` and `JSONDecodable` on the direct path.
    ///
    /// - Parameters:
    ///   - type: The model type.
    ///   - bytes: UTF-8 JSON bytes, such as `Data`, `[UInt8]` or an `ArraySlice`.
    ///   - coding: The coding strategies and limits.
    /// - Returns: The decoded model.
    /// - Throws: `JSONFailure` for malformed input or exceeded limits, `DecodingError` for model mismatches.
    public static func decode<T: Decodable & JSONDecodable>(_ type: T.Type, from bytes: some Collection<UInt8>, coding: JSONCodingOptions = .init()) throws -> T {
        try Decoder(coding: coding).decode(type, from: bytes)
    }
    /// Encodes a model as compact JSON bytes with default strategies.
    ///
    /// `try JSON.encode(user)` is `JSON.Encoder().encode(user)`.
    ///
    /// - Parameters:
    ///   - value: The model.
    ///   - coding: The coding strategies and limits.
    /// - Returns: UTF-8 JSON bytes.
    /// - Throws: `EncodingError` for values JSON cannot hold, `JSONFailure` for exceeded limits.
    public static func encode<T: Encodable>(_ value: T, coding: JSONCodingOptions = .init()) throws -> Data {
        try Encoder(coding: coding).encode(value)
    }
    /// Encodes a model on the direct path as compact JSON bytes.
    ///
    /// - Parameters:
    ///   - value: The model.
    ///   - coding: The coding strategies and limits.
    /// - Returns: UTF-8 JSON bytes.
    /// - Throws: `EncodingError` for values JSON cannot hold, `JSONFailure` for exceeded limits.
    public static func encode<T: JSONEncodable>(_ value: T, coding: JSONCodingOptions = .init()) throws -> Data {
        try Encoder(coding: coding).encode(value)
    }
    /// Encodes a model that is both `Encodable` and `JSONEncodable` on the direct path.
    ///
    /// - Parameters:
    ///   - value: The model.
    ///   - coding: The coding strategies and limits.
    /// - Returns: UTF-8 JSON bytes.
    /// - Throws: `EncodingError` for values JSON cannot hold, `JSONFailure` for exceeded limits.
    public static func encode<T: Encodable & JSONEncodable>(_ value: T, coding: JSONCodingOptions = .init()) throws -> Data {
        try Encoder(coding: coding).encode(value)
    }
}
