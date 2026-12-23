// SPDX-License-Identifier: Apache-2.0
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// A type that decodes itself straight from a ``JSONReader``, without `Decoder`
/// containers, coding-key strings or an intermediate tree.
///
/// `@JSONCodable` (Swift-JSON-Macros) generates conformances. A hand-written one
/// reads exactly one value:
///
/// ```swift
/// extension Point: JSONDecodable {
///     static let fields = JSONFieldTable(["x", "y"])
///     static func decode(from reader: inout JSONReader) throws -> Point {
///         var x: Double?, y: Double?
///         var object = try reader.beginObject()
///         while let field = try reader.nextField(in: fields, &object) {
///             switch field {
///             case 0: x = try reader.decode(Double.self)
///             case 1: y = try reader.decode(Double.self)
///             default: try reader.skipValue()
///             }
///         }
///         guard let x else { throw reader.missingField(0, in: fields) }
///         guard let y else { throw reader.missingField(1, in: fields) }
///         return Point(x: x, y: y)
///     }
/// }
/// ```
public protocol JSONDecodable {
    /// Reads one value of this type from `reader`.
    ///
    /// - Parameter reader: The reader positioned at the value to decode.
    static func decode(from reader: inout JSONReader) throws -> Self
}

extension JSONParser {
    /// Decodes a `JSONDecodable` model straight from the input bytes.
    ///
    /// The model reads the input in one pass. Accepted inputs, limits and failures are
    /// those of Codable decoding; `coding.unknownMembers` decides about members the
    /// model does not know; date and data strategies apply as on the Codable path.
    /// - Returns: The decoded model.
    /// - Throws: `JSONFailure` for syntax, admission or configuration failure,
    ///   `DecodingError` for model failures, caller errors, or cancellation.
    ///
    /// - Parameters:
    ///   - type: The target Swift type.
    ///   - bytes: The strict UTF-8 input bytes, such as `Data`, `[UInt8]` or an `ArraySlice`.
    ///   - coding: Limits (intersected with the facade's) and the unknown-member policy.
    public func decode<T: JSONDecodable>(_ type: T.Type, from bytes: some Collection<UInt8>, coding: JSONCodingOptions = .init()) throws -> T {
        try JSONReader.decode(type, from: [UInt8](bytes), syntax: options.syntax, interoperability: options.interoperability,
                              limits: try options.limits.intersection(coding.limits),
                              coding: coding)
    }
    /// Decodes a model that is both `Decodable` and `JSONDecodable` on the direct path.
    ///
    /// - Returns: The decoded model.
    /// - Throws: As the `JSONDecodable`-only overload: `JSONFailure` for input failures, `DecodingError` for model failures.
    ///
    /// - Parameters:
    ///   - type: The target Swift type.
    ///   - bytes: The strict UTF-8 input bytes, such as `Data`, `[UInt8]` or an `ArraySlice`.
    ///   - coding: Limits (intersected with the facade's) and the unknown-member policy.
    public func decode<T: Decodable & JSONDecodable>(_ type: T.Type, from bytes: some Collection<UInt8>, coding: JSONCodingOptions = .init()) throws -> T {
        try JSONReader.decode(type, from: [UInt8](bytes), syntax: options.syntax, interoperability: options.interoperability,
                              limits: try options.limits.intersection(coding.limits),
                              coding: coding)
    }
}

// MARK: Library conformances

extension Bool: JSONDecodable {
    /// Reads a JSON boolean.
    ///
    /// - Parameter reader: The reader positioned at the value to decode.
    @inline(__always) public static func decode(from reader: inout JSONReader) throws -> Bool { try reader.decode(Bool.self) }
}
extension String: JSONDecodable {
    /// Reads a JSON string.
    ///
    /// - Parameter reader: The reader positioned at the value to decode.
    @inline(__always) public static func decode(from reader: inout JSONReader) throws -> String { try reader.decode(String.self) }
}
extension Double: JSONDecodable {
    /// Reads a JSON number rounded to the nearest finite value.
    ///
    /// - Parameter reader: The reader positioned at the value to decode.
    @inline(__always) public static func decode(from reader: inout JSONReader) throws -> Double { try reader.decode(Double.self) }
}
extension Float: JSONDecodable {
    /// Reads a JSON number rounded to the nearest finite value.
    ///
    /// - Parameter reader: The reader positioned at the value to decode.
    @inline(__always) public static func decode(from reader: inout JSONReader) throws -> Float { try reader.decode(Float.self) }
}
extension Int: JSONDecodable {
    /// Reads an exact JSON integer in range.
    ///
    /// - Parameter reader: The reader positioned at the value to decode.
    @inline(__always) public static func decode(from reader: inout JSONReader) throws -> Int { try reader.decode(Int.self) }
}
extension Int8: JSONDecodable {
    /// Reads an exact JSON integer in range.
    ///
    /// - Parameter reader: The reader positioned at the value to decode.
    @inline(__always) public static func decode(from reader: inout JSONReader) throws -> Int8 { try reader.decode(Int8.self) }
}
extension Int16: JSONDecodable {
    /// Reads an exact JSON integer in range.
    ///
    /// - Parameter reader: The reader positioned at the value to decode.
    @inline(__always) public static func decode(from reader: inout JSONReader) throws -> Int16 { try reader.decode(Int16.self) }
}
extension Int32: JSONDecodable {
    /// Reads an exact JSON integer in range.
    ///
    /// - Parameter reader: The reader positioned at the value to decode.
    @inline(__always) public static func decode(from reader: inout JSONReader) throws -> Int32 { try reader.decode(Int32.self) }
}
extension Int64: JSONDecodable {
    /// Reads an exact JSON integer in range.
    ///
    /// - Parameter reader: The reader positioned at the value to decode.
    @inline(__always) public static func decode(from reader: inout JSONReader) throws -> Int64 { try reader.decode(Int64.self) }
}
extension UInt: JSONDecodable {
    /// Reads an exact JSON integer in range.
    ///
    /// - Parameter reader: The reader positioned at the value to decode.
    @inline(__always) public static func decode(from reader: inout JSONReader) throws -> UInt { try reader.decode(UInt.self) }
}
extension UInt8: JSONDecodable {
    /// Reads an exact JSON integer in range.
    ///
    /// - Parameter reader: The reader positioned at the value to decode.
    @inline(__always) public static func decode(from reader: inout JSONReader) throws -> UInt8 { try reader.decode(UInt8.self) }
}
extension UInt16: JSONDecodable {
    /// Reads an exact JSON integer in range.
    ///
    /// - Parameter reader: The reader positioned at the value to decode.
    @inline(__always) public static func decode(from reader: inout JSONReader) throws -> UInt16 { try reader.decode(UInt16.self) }
}
extension UInt32: JSONDecodable {
    /// Reads an exact JSON integer in range.
    ///
    /// - Parameter reader: The reader positioned at the value to decode.
    @inline(__always) public static func decode(from reader: inout JSONReader) throws -> UInt32 { try reader.decode(UInt32.self) }
}
extension UInt64: JSONDecodable {
    /// Reads an exact JSON integer in range.
    ///
    /// - Parameter reader: The reader positioned at the value to decode.
    @inline(__always) public static func decode(from reader: inout JSONReader) throws -> UInt64 { try reader.decode(UInt64.self) }
}
extension JSONNumber: JSONDecodable {
    /// Reads an exact JSON number with its original spelling.
    ///
    /// - Parameter reader: The reader positioned at the value to decode.
    public static func decode(from reader: inout JSONReader) throws -> JSONNumber { try reader.decodeNumber() }
}
extension JSON: JSONDecodable {
    /// Reads any JSON value.
    ///
    /// - Parameter reader: The reader positioned at the value to decode.
    public static func decode(from reader: inout JSONReader) throws -> JSON { try reader.decodeJSON() }
}
extension Optional: JSONDecodable where Wrapped: JSONDecodable {
    /// Reads null as nil, any other value as `Wrapped`.
    ///
    /// - Parameter reader: The reader positioned at the value to decode.
    @inlinable public static func decode(from reader: inout JSONReader) throws -> Wrapped? {
        if try reader.decodeNil() { return nil }
        return try Wrapped.decode(from: &reader)
    }
}
extension Array: JSONDecodable where Element: JSONDecodable {
    /// Reads a JSON array of `Element` values.
    ///
    /// - Parameter reader: The reader positioned at the value to decode.
    @inlinable public static func decode(from reader: inout JSONReader) throws -> [Element] {
        try reader.beginArray()
        var result: [Element] = []
        while try reader.nextElement() { result.append(try Element.decode(from: &reader)) }
        return result
    }
}
extension Dictionary: JSONDecodable where Key == String, Value: JSONDecodable {
    /// Reads a JSON object; fails when Swift String equality would merge distinct keys.
    ///
    /// - Parameter reader: The reader positioned at the value to decode.
    @inlinable public static func decode(from reader: inout JSONReader) throws -> [String: Value] {
        _ = try reader.beginObject()
        var result: [String: Value] = [:]
        var members = 0
        while let key = try reader.nextKey() {
            result[key] = try Value.decode(from: &reader)
            members &+= 1
        }
        guard result.count == members else {
            throw reader.dataCorrupted("String dictionary cannot preserve scalar-distinct JSON keys")
        }
        return result
    }
}
extension Date: JSONDecodable {
    /// Reads a date with the configured date strategy.
    ///
    /// - Parameter reader: The reader positioned at the value to decode.
    public static func decode(from reader: inout JSONReader) throws -> Date { try reader.decode(Date.self) }
}
extension Data: JSONDecodable {
    /// Reads data with the configured data strategy.
    ///
    /// - Parameter reader: The reader positioned at the value to decode.
    public static func decode(from reader: inout JSONReader) throws -> Data { try reader.decode(Data.self) }
}
extension URL: JSONDecodable {
    /// Reads a URL from its absolute string.
    ///
    /// - Parameter reader: The reader positioned at the value to decode.
    public static func decode(from reader: inout JSONReader) throws -> URL { try reader.decode(URL.self) }
}
extension Decimal: JSONDecodable {
    /// Reads a decimal from a JSON number.
    ///
    /// - Parameter reader: The reader positioned at the value to decode.
    public static func decode(from reader: inout JSONReader) throws -> Decimal { try reader.decode(Decimal.self) }
}

// MARK: Library JSONEncodable conformances

extension Bool: JSONEncodable {
    /// Writes a JSON boolean.
    ///
    /// - Parameter emitter: The emitter that receives the encoded value.
    @inline(__always) public func encode(to emitter: inout JSONEmitter) throws { try emitter.encode(self) }
}
extension String: JSONEncodable {
    /// Writes a JSON string.
    ///
    /// - Parameter emitter: The emitter that receives the encoded value.
    @inline(__always) public func encode(to emitter: inout JSONEmitter) throws { try emitter.encode(self) }
}
extension Double: JSONEncodable {
    /// Writes a JSON number.
    ///
    /// - Parameter emitter: The emitter that receives the encoded value.
    @inline(__always) public func encode(to emitter: inout JSONEmitter) throws { try emitter.encode(self) }
}
extension Float: JSONEncodable {
    /// Writes a JSON number.
    ///
    /// - Parameter emitter: The emitter that receives the encoded value.
    @inline(__always) public func encode(to emitter: inout JSONEmitter) throws { try emitter.encode(self) }
}
extension Int: JSONEncodable {
    /// Writes a JSON number.
    ///
    /// - Parameter emitter: The emitter that receives the encoded value.
    @inline(__always) public func encode(to emitter: inout JSONEmitter) throws { try emitter.encode(self) }
}
extension Int8: JSONEncodable {
    /// Writes a JSON number.
    ///
    /// - Parameter emitter: The emitter that receives the encoded value.
    @inline(__always) public func encode(to emitter: inout JSONEmitter) throws { try emitter.encode(self) }
}
extension Int16: JSONEncodable {
    /// Writes a JSON number.
    ///
    /// - Parameter emitter: The emitter that receives the encoded value.
    @inline(__always) public func encode(to emitter: inout JSONEmitter) throws { try emitter.encode(self) }
}
extension Int32: JSONEncodable {
    /// Writes a JSON number.
    ///
    /// - Parameter emitter: The emitter that receives the encoded value.
    @inline(__always) public func encode(to emitter: inout JSONEmitter) throws { try emitter.encode(self) }
}
extension Int64: JSONEncodable {
    /// Writes a JSON number.
    ///
    /// - Parameter emitter: The emitter that receives the encoded value.
    @inline(__always) public func encode(to emitter: inout JSONEmitter) throws { try emitter.encode(self) }
}
extension UInt: JSONEncodable {
    /// Writes a JSON number.
    ///
    /// - Parameter emitter: The emitter that receives the encoded value.
    @inline(__always) public func encode(to emitter: inout JSONEmitter) throws { try emitter.encode(self) }
}
extension UInt8: JSONEncodable {
    /// Writes a JSON number.
    ///
    /// - Parameter emitter: The emitter that receives the encoded value.
    @inline(__always) public func encode(to emitter: inout JSONEmitter) throws { try emitter.encode(self) }
}
extension UInt16: JSONEncodable {
    /// Writes a JSON number.
    ///
    /// - Parameter emitter: The emitter that receives the encoded value.
    @inline(__always) public func encode(to emitter: inout JSONEmitter) throws { try emitter.encode(self) }
}
extension UInt32: JSONEncodable {
    /// Writes a JSON number.
    ///
    /// - Parameter emitter: The emitter that receives the encoded value.
    @inline(__always) public func encode(to emitter: inout JSONEmitter) throws { try emitter.encode(self) }
}
extension UInt64: JSONEncodable {
    /// Writes a JSON number.
    ///
    /// - Parameter emitter: The emitter that receives the encoded value.
    @inline(__always) public func encode(to emitter: inout JSONEmitter) throws { try emitter.encode(self) }
}
extension JSONNumber: JSONEncodable {
    /// Writes the exact number.
    ///
    /// - Parameter emitter: The emitter that receives the encoded value.
    public func encode(to emitter: inout JSONEmitter) throws { try emitter.encode(self) }
}
extension JSON: JSONEncodable {
    /// Writes the value.
    ///
    /// - Parameter emitter: The emitter that receives the encoded value.
    public func encode(to emitter: inout JSONEmitter) throws { try emitter.encode(self) }
}
extension Date: JSONEncodable {
    /// Writes a date with the configured date strategy.
    ///
    /// - Parameter emitter: The emitter that receives the encoded value.
    public func encode(to emitter: inout JSONEmitter) throws { try emitter.encode(self) }
}
extension Data: JSONEncodable {
    /// Writes data with the configured data strategy.
    ///
    /// - Parameter emitter: The emitter that receives the encoded value.
    public func encode(to emitter: inout JSONEmitter) throws { try emitter.encode(self) }
}
extension URL: JSONEncodable {
    /// Writes the absolute string.
    ///
    /// - Parameter emitter: The emitter that receives the encoded value.
    public func encode(to emitter: inout JSONEmitter) throws { try emitter.encode(self) }
}
extension Decimal: JSONEncodable {
    /// Writes a JSON number.
    ///
    /// - Parameter emitter: The emitter that receives the encoded value.
    public func encode(to emitter: inout JSONEmitter) throws { try emitter.encode(self) }
}
extension Optional: JSONEncodable where Wrapped: JSONEncodable {
    /// Writes nil as null.
    ///
    /// - Parameter emitter: The emitter that receives the encoded value.
    @inlinable public func encode(to emitter: inout JSONEmitter) throws {
        if let value = self { try value.encode(to: &emitter) } else { try emitter.encodeNil() }
    }
}
extension Array: JSONEncodable where Element: JSONEncodable {
    /// Writes a JSON array.
    ///
    /// - Parameter emitter: The emitter that receives the encoded value.
    @inlinable public func encode(to emitter: inout JSONEmitter) throws {
        try emitter.beginArray()
        for element in self { try element.encode(to: &emitter) }
        try emitter.endArray()
    }
}
extension Dictionary: JSONEncodable where Key == String, Value: JSONEncodable {
    /// Writes a JSON object in the dictionary's iteration order (or sorted, per the writing options).
    ///
    /// - Parameter emitter: The emitter that receives the encoded value.
    @inlinable public func encode(to emitter: inout JSONEmitter) throws {
        try emitter.beginObject()
        for (key, value) in self { try emitter.writeKey(key); try value.encode(to: &emitter) }
        try emitter.endObject()
    }
}
