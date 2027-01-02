// SPDX-License-Identifier: Apache-2.0
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
/// External decoders may already have rounded numbers or collapsed scalar-distinct keys.
/// Use JSONParser and JSONValueDecoder for complete source fidelity.
extension JSONNumber: Codable {
    /// Decodes through the supplied coder. Native coding preserves exact payloads;
    /// foreign coders determine available number and key fidelity.
    ///
    /// - Throws: Type/conversion errors or the supplied coder's errors.
    ///
    /// - Parameters:
    ///   - decoder: The supplied decoder; external coders determine their available source fidelity.
    public init(from decoder: any Decoder) throws {
        if let native = decoder as? JSONNativeDecoder {
            guard native.tape.isNumber(native.node) else { throw native.mismatch(Self.self) }; self = native.tape.number(native.node); return
        }
        let container = try decoder.singleValueContainer()
        if let integer = try? container.decode(Int64.self) { self.init(integer: integer); return }
        if let integer = try? container.decode(UInt64.self) { self.init(integer: integer); return }
        if var decimal = try? container.decode(Decimal.self), !decimal.isNaN {
            try self.init(parsing: JSONDecimalBridge.text(&decimal)); return
        }
        throw DecodingError.typeMismatch(Self.self, .init(codingPath: decoder.codingPath, debugDescription: "Exact Int64, UInt64 or Decimal required"))
    }
    /// Encodes through the supplied coder; native JSON coding preserves exact payloads.
    ///
    /// Foreign encoders determine their available numeric and key fidelity. Their
    /// work is outside the native operation meter.
    /// - Throws: The supplied coder's errors, or exact number conversion failure.
    ///
    /// - Parameters:
    ///   - encoder: The supplied encoder; external coders determine available numeric/key fidelity.
    public func encode(to encoder: any Encoder) throws {
        if let native = encoder as? JSONNativeEncoder { try native.set(.number(self)); return }
        if let native = encoder as? JSONStreamEncoder { try native.set(.number(self)); return }
        var container = encoder.singleValueContainer()
        if let integer = try? integer(as: Int64.self) { try container.encode(integer); return }
        if let integer = try? integer(as: UInt64.self) { try container.encode(integer); return }
        do { try container.encode(decimalValue()) }
        catch { throw EncodingError.invalidValue(self, .init(codingPath: encoder.codingPath, debugDescription: "External encoder cannot represent exact number", underlyingError: error)) }
    }
}
extension JSON: Codable {
    /// Decodes through the supplied coder. Native coding preserves exact payloads;
    /// foreign coders determine available number and key fidelity.
    ///
    /// - Throws: Type/conversion errors or the supplied coder's errors.
    ///
    /// - Parameters:
    ///   - decoder: The supplied decoder; external coders determine their available source fidelity.
    public init(from decoder: any Swift.Decoder) throws {
        if let native = decoder as? JSONNativeDecoder { self = try native.value(); return }
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null; return }
        if let boolean = try? container.decode(Bool.self) { self = .boolean(boolean); return }
        if let string = try? container.decode(String.self) { self = .string(string); return }
        if let number = try? container.decode(JSONNumber.self) { self = .number(number); return }
        if var array = try? decoder.unkeyedContainer() {
            var values: [JSON] = []
            while !array.isAtEnd { values.append(try array.decode(JSON.self)) }
            self = .array(values); return
        }
        let object = try decoder.container(keyedBy: JSONCodingKey.self)
        var members: [JSONMember] = []
        for key in object.allKeys { members.append(JSONMember(key.stringValue, value: try object.decode(JSON.self, forKey: key))) }
        self = .object(try JSONObject(members: members))
    }
    /// Encodes through the supplied coder; native JSON coding preserves exact payloads.
    ///
    /// Foreign encoders determine their available numeric and key fidelity. Their
    /// work is outside the native operation meter.
    /// - Throws: The supplied coder's errors, or exact number conversion failure.
    ///
    /// - Parameters:
    ///   - encoder: The supplied encoder; external coders determine available numeric/key fidelity.
    public func encode(to encoder: any Swift.Encoder) throws {
        if let native = encoder as? JSONNativeEncoder { try native.set(self); return }
        if let native = encoder as? JSONStreamEncoder { try native.set(self); return }
        switch self {
        case .null: var c = encoder.singleValueContainer(); try c.encodeNil()
        case .boolean(let value): var c = encoder.singleValueContainer(); try c.encode(value)
        case .string(let value): var c = encoder.singleValueContainer(); try c.encode(value)
        case .number(let value): try value.encode(to: encoder)
        case .array(let values): var c = encoder.unkeyedContainer(); for value in values { try c.encode(value) }
        case .object(let object):
            var c = encoder.container(keyedBy: JSONCodingKey.self)
            for member in object { try c.encode(member.value, forKey: JSONCodingKey(member.key.string)) }
        }
    }
}

extension JSONObject: Codable {
    /// Decodes through the supplied coder. Native coding preserves exact payloads;
    /// foreign coders determine available number and key fidelity.
    ///
    /// - Throws: Type/conversion errors or the supplied coder's errors.
    ///
    /// - Parameters:
    ///   - decoder: The supplied decoder; external coders determine their available source fidelity.
    public init(from decoder: any Decoder) throws {
        let value = try JSON(from: decoder)
        guard case .object(let object) = value else {
            throw DecodingError.typeMismatch(Self.self, .init(codingPath: decoder.codingPath,
                debugDescription: "JSON object required"))
        }
        self = object
    }
    /// Encodes through the supplied coder; native JSON coding preserves exact payloads.
    ///
    /// Foreign encoders determine their available numeric and key fidelity. Their
    /// work is outside the native operation meter.
    /// - Throws: The supplied coder's errors, or exact number conversion failure.
    ///
    /// - Parameters:
    ///   - encoder: The supplied encoder; external coders determine available numeric/key fidelity.
    public func encode(to encoder: any Encoder) throws { try JSON.object(self).encode(to: encoder) }
}

extension KeyedEncodingContainer {
    /// Omits absent fields, encodes null explicitly, and encodes present values.
    ///
    /// - Throws: The underlying encoder or caller value error.
    ///
    /// - Parameters:
    ///   - presence: Absent, explicit null or a present non-null value.
    ///   - key: The destination key.
    public mutating func encodePresence<T: Encodable>(_ presence: JSONPresence<T>, forKey key: Key) throws {
        switch presence { case .absent: break; case .null: try encodeNil(forKey: key); case .value(let value): try encode(value, forKey: key) }
    }
}
extension KeyedDecodingContainer {
    /// Distinguishes a missing key, explicit null and a decoded non-null value.
    ///
    /// - Returns: The field presence without manufacturing a default.
    /// - Throws: The underlying decoder or caller type error.
    ///
    /// - Parameters:
    ///   - type: The target Swift type.
    ///   - key: The destination key.
    public func decodePresence<T: Decodable>(_ type: T.Type, forKey key: Key) throws -> JSONPresence<T> {
        if !contains(key) { return .absent }
        if try decodeNil(forKey: key) { return .null }
        return .value(try decode(type, forKey: key))
    }
}
extension JSONParser {
    /// Decodes a model with native value-based Codable.
    ///
    /// Integer conversions are exact; binary floating results require finite rounding.
    /// - Returns: The caller model.
    /// - Throws: Type/conversion errors, collapsed scalar keys, caller errors, resource failure or cancellation.
    ///
    /// - Parameters:
    ///   - type: The target Swift type.
    ///   - bytes: The strict UTF-8 input bytes, such as `Data`, `[UInt8]` or an `ArraySlice`.
    ///   - coding: Native Codable strategies; composed byte coding intersects these limits with facade limits.
    public func decode<T: Decodable>(_ type: T.Type, from bytes: some Collection<UInt8>, coding: JSONCodingOptions = .init()) throws -> T {
        let meter = try JSONWorkMeter(limits: try options.limits.intersection(coding.limits), domain: .coding)
        let state = JSONCodingState(options: coding, meter: meter)
        // Admit the whole input before copying it once in bulk.
        let count = UInt64(bytes.count)
        try state.meter.require(.inputBytes, count); try state.meter.work(count); try state.meter.retain(count)
        let bytes = [UInt8](bytes)
        // The parser writes a flat tape instead of JSON values; the decoder reads it in place.
        let tape = try JSONBufferParser(bytes, syntax: options.syntax, interoperability: options.interoperability, sink: JSONTapeSink(capacity: bytes.count / 8)).parse(meter: &state.meter)
        let result = try JSONNativeDecoder(tape: tape, state: state, codingPath: []).decode(type)
        try state.check(); return result
    }
}
extension JSONWriter {
    /// Encodes a Codable value using native exact JSON coding.
    ///
    /// Caller callback errors propagate; encoding and any composed writing share work.
    /// - Returns: The complete strict UTF-8 JSON document.
    /// - Throws: Coding, conversion, resource or configuration errors, or cancellation.
    ///
    /// - Parameters:
    ///   - value: The Encodable model to encode before writing under one cumulative budget.
    ///   - coding: Native Codable strategies; composed byte coding intersects these limits with facade limits.
    public func encode<T: Encodable>(_ value: T, coding: JSONCodingOptions = .init()) throws -> Data {
        // The encoder admits every value, key and container as it writes it, without
        // building or re-admitting JSON.
        return Data(try encodedBytes(value, coding: coding))
    }
    /// Encodes a Codable value and appends the document to a byte buffer.
    ///
    /// An empty buffer takes the bytes without a copy. The buffer is unchanged when encoding fails.
    /// - Throws: Coding, conversion, resource or configuration errors, or cancellation.
    ///
    /// - Parameters:
    ///   - value: The Encodable model.
    ///   - buffer: The bytes to append to.
    ///   - coding: Native Codable strategies; their limits intersect the facade's.
    public func encode<T: Encodable>(_ value: T, into buffer: inout [UInt8], coding: JSONCodingOptions = .init()) throws {
        JSONWriter.append(try encodedBytes(value, coding: coding), to: &buffer)
    }
    private func encodedBytes<T: Encodable>(_ value: T, coding: JSONCodingOptions) throws -> [UInt8] {
        let meter = try JSONWorkMeter(limits: try options.limits.intersection(coding.limits), domain: .coding)
        let state = JSONCodingState(options: coding, meter: meter)
        let bytes: [UInt8]
        // Profiles that refuse texts, numbers or roots judge the finished document.
        // Below the smallest named work profile, select the tree before invoking
        // caller code: scratch movement/expansion can cost more on the hybrid
        // path, and a tight existing caller budget must not become a regression.
        // There is no fallback after a callback, and ordinary named profiles
        // retain the streaming path.
        if options.interoperability == .unrestricted,
           options.indentation.map({ (0...8).contains($0) }) ?? true,
           state.meter.limits[.workUnits] >= JSONLimits.conservative[.workUnits] {
            bytes = try JSONStreamWriter.encode(value, options: options, state: state)
        }
        else { bytes = try write(encoded: JSONValueEncoder.encodeBox(value, state: state), meter: &state.meter) }
        try state.meter.work(UInt64(bytes.count)); try state.meter.retain(UInt64(bytes.count))
        try state.check()
        return bytes
    }
}
