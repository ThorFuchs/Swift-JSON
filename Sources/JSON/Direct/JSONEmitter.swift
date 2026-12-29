// SPDX-License-Identifier: Apache-2.0
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// A type that writes itself straight into a ``JSONEmitter``, without `Encoder`
/// containers, coding-key strings or an intermediate tree.
///
/// `@JSONCodable` (Swift-JSON-Macros) generates conformances. A hand-written one
/// writes exactly one value; optional fields are left out when nil, as synthesized
/// Codable does:
///
/// ```swift
/// extension Point: JSONEncodable {
///     func encode(to emitter: inout JSONEmitter) throws {
///         try emitter.beginObject()
///         try emitter.writeKey(0, in: Self.fields); try emitter.encode(x)
///         if let y { try emitter.writeKey(1, in: Self.fields); try emitter.encode(y) }
///         try emitter.endObject()
///     }
/// }
/// ```
public protocol JSONEncodable {
    /// Writes this value as one JSON value.
    ///
    /// - Parameter emitter: The emitter that receives the encoded value.
    func encode(to emitter: inout JSONEmitter) throws
}

/// Writes models straight to UTF-8 bytes.
///
/// `JSONEncodable` code writes objects key by key (field names come pre-quoted from
/// a ``JSONFieldTable``), arrays element by element and scalars from Swift values.
/// The bytes are those of `JSONWriter.encode` for the same model and every
/// `JSONWritingOptions`: indentation, sorted keys and number spelling. Sorted objects
/// are reordered when they close. Depth, node, member, item, text, output and
/// retained-byte ceilings are checked as values are written; the emitter keeps no
/// value tree, so it charges less than the Codable path and succeeds whenever it does.
public struct JSONEmitter: ~Copyable {
    private var bytes: [UInt8] = []
    private var charged = 0
    private var meter: JSONWorkMeter
    private let options: JSONWritingOptions
    private let coding: JSONCodingOptions
    private var frames = JSONFrameStack(idle: JSONEmitterFrame(object: false))
    /// The members of open objects when keys are sorted, innermost last.
    private var orders: [JSONEmitterOrder] = []
    private var rootWritten = false
    /// Inside a `JSON` value: its root's frame count. Its levels count from its root,
    /// as Codable encoding admits a `JSON` value on its own.
    private var depthBase = 0
    private static let flushThreshold = 1 << 14

    package init(options: JSONWritingOptions, coding: JSONCodingOptions) throws {
        if let indentation = options.indentation, !(0...8).contains(indentation) { throw JSONFailure(.configuration, code: .invalidLimits) }
        var meter = try JSONWorkMeter(limits: try options.limits.intersection(coding.limits), domain: .coding)
        try meter.retain(JSONLogicalWeights.frame)
        self.meter = meter; self.options = options; self.coding = coding
    }

    /// Encodes one model into a complete document.
    package static func encode<T: JSONEncodable>(_ value: T, options: JSONWritingOptions, coding: JSONCodingOptions) throws -> [UInt8] {
        var emitter = try JSONEmitter(options: options, coding: coding)
        try value.encode(to: &emitter)
        return try emitter.finish()
    }
    private consuming func finish() throws -> [UInt8] {
        guard rootWritten, frames.isEmpty else {
            throw EncodingError.invalidValue("incomplete", .init(codingPath: [], debugDescription: "No complete value was encoded"))
        }
        try flush()
        try meter.release(JSONLogicalWeights.frame)
        // The returned copy, as `JSONWriter.encode` charges it.
        try meter.work(UInt64(bytes.count)); try meter.retain(UInt64(bytes.count))
        return bytes
    }

    // MARK: Output accounting (as JSONBufferWriter)

    @inline(__always) private mutating func flushIfNeeded() throws {
        if bytes.count &- charged >= Self.flushThreshold { try flush() }
    }
    private mutating func flush() throws {
        let pending = UInt64(bytes.count - charged)
        guard pending > 0 else { return }
        let fits = min(JSONBufferHeadroom.of(meter, .outputBytes), JSONBufferHeadroom.of(meter, .retainedBytes))
        if pending <= fits {
            try meter.charge(.outputBytes, pending); try meter.retain(pending)
        } else {
            if fits > 0 { try meter.charge(.outputBytes, fits); try meter.retain(fits) }
            for _ in fits..<pending { try meter.charge(.outputBytes); try meter.retain(1) }
        }
        charged = bytes.count
    }

    // MARK: Paths and failures

    /// The path of the value about to be written.
    public var codingPath: [any CodingKey] {
        var path: [any CodingKey] = []
        for (position, frame) in frames.all.enumerated() {
            if frame.object {
                guard frame.count > 0 else { break }
                path.append(JSONCodingKey(keyText(at: frame.keyStart)))
            } else {
                let index = position == frames.count &- 1 ? frame.count : frame.count &- 1
                path.append(JSONCodingKey(index: Int(index)))
            }
        }
        return path
    }
    /// The decoded text of the quoted key written at `offset`.
    private func keyText(at offset: Int) -> String {
        var lexer = JSONBufferLexer(Array(bytes[(offset + 1)...]))
        guard var scratch = try? JSONWorkMeter(limits: .offline, domain: .coding),
              let text = try? lexer.string(key: true, meter: &scratch) else { return "" }
        return text.string(in: lexer.bytes)
    }
    private func misuse(_ message: String) -> EncodingError {
        .invalidValue(message, .init(codingPath: codingPath, debugDescription: "JSONEmitter misuse: " + message))
    }
    /// A Codable-shaped failure for a value that has no JSON form.
    ///
    /// - Parameters:
    ///   - value: The value to write.
    ///   - description: A description of the problem for the error context.
    public func invalidValue(_ value: Any, _ description: String) -> EncodingError {
        .invalidValue(value, .init(codingPath: codingPath, debugDescription: description))
    }

    // MARK: Structure

    private mutating func newline(_ depth: Int) throws {
        guard let indentation = options.indentation else { return }
        let (units, overflow) = depth.multipliedReportingOverflow(by: indentation)
        guard !overflow else { throw JSONFailure(.configuration, code: .invalidLimits) }
        bytes.append(10)
        if units > 0 { bytes.append(contentsOf: repeatElement(options.indentationUnit == .spaces ? 32 : 9, count: units)) }
    }
    /// The separator, indentation and charges before a value.
    @inline(__always) private mutating func beginValue(container: Bool = false) throws {
        if frames.isEmpty {
            guard !rootWritten else { throw misuse("a second root value") }
            if !container { try options.interoperability.admitScalarRoot() }
            rootWritten = true
        } else {
            if frames.top.object {
                guard frames.top.keyPending else { throw misuse("a member value without a key") }
                frames.top.keyPending = false
            } else {
                if frames.top.count > 0 { bytes.append(44) }
                try newline(frames.count)
                frames.top.count = try meter.adding(.arrayItems, frames.top.count, 1)
            }
        }
        // A value's level is its number of enclosing containers, as for Codable
        // child values; the root is level 0.
        if frames.count > depthBase { try meter.require(.maxDepth, UInt64(frames.count &- depthBase)) }
        try meter.charge(.nodes); try meter.work()
    }

    /// Opens an object; write members with ``writeKey(_:in:)`` or ``writeKey(_:)`` and a value each.
    public mutating func beginObject() throws { try open(object: true) }
    /// Opens an array; write its elements with the `encode` methods.
    public mutating func beginArray() throws { try open(object: false) }
    private mutating func open(object: Bool) throws {
        try beginValue(container: true)
        try meter.retain(JSONLogicalWeights.frame)
        bytes.append(object ? 123 : 91)
        frames.push(JSONEmitterFrame(object: object))
        if object && options.keyOrder == .scalar { orders.append(JSONEmitterOrder()) }
    }
    /// Closes the innermost object.
    public mutating func endObject() throws { try close(object: true) }
    /// Closes the innermost array.
    public mutating func endArray() throws { try close(object: false) }
    private mutating func close(object: Bool) throws {
        let frame = frames.top
        guard !frames.isEmpty, frame.object == object, !frame.keyPending else {
            throw misuse(object ? "endObject without an open object or after a key" : "endArray without an open array")
        }
        frames.pop()
        let order = object && options.keyOrder == .scalar ? orders.removeLast() : nil
        if frame.count > 0 {
            if let order, frame.count > 1 { try sortMembers(order) }
            try newline(frames.count)
        }
        bytes.append(object ? 125 : 93)
        try meter.release(JSONLogicalWeights.frame)
        try flushIfNeeded()
    }
    /// Reorders a closed object's member texts by unsigned UTF-8 key order, the
    /// writer's scalar key order.
    private mutating func sortMembers(_ frame: JSONEmitterOrder) throws {
        let count = UInt64(frame.starts.count), regionStart = frame.starts[0]
        let region = UInt64(bytes.count - regionStart)
        try meter.retain(count * JSONLogicalWeights.member + region)
        try meter.work(count * UInt64(max(1, UInt64.bitWidth - count.leadingZeroBitCount)) + region)
        let order = frame.keys.indices.sorted { frame.keys[$0].lexicographicallyPrecedes(frame.keys[$1]) }
        var sorted: [UInt8] = []
        sorted.reserveCapacity(Int(region))
        for (position, member) in order.enumerated() {
            if position > 0 { sorted.append(44) }
            let start = frame.starts[member]
            let end = member + 1 < frame.starts.count ? frame.starts[member + 1] - 1 : bytes.count
            sorted.append(contentsOf: bytes[start..<end])
        }
        bytes.replaceSubrange(regionStart..., with: sorted)
        try meter.release(count * JSONLogicalWeights.member + region)
    }

    /// Writes the key of field `field` of `table`; a value must follow.
    ///
    /// - Parameters:
    ///   - field: The index of the field in `table`.
    ///   - table: The field table of the model being coded.
    public mutating func writeKey(_ field: Int, in table: JSONFieldTable) throws {
        try beginKey(raw: options.keyOrder == .scalar ? table.keys[field] : [])
        try meter.work(UInt64(table.keys[field].count))
        try options.interoperability.admit(text: table.keys[field], meter: &meter)
        bytes.append(contentsOf: table.quotedKeys[field])
        endKey()
    }
    /// Writes a member key (string-keyed dictionaries); a value must follow.
    ///
    /// - Parameter key: The member name to write.
    public mutating func writeKey(_ key: String) throws {
        try beginKey(raw: options.keyOrder == .scalar ? Array(key.utf8) : [])
        try quoted(key)
        endKey()
    }
    @inline(__always) private mutating func beginKey(raw: [UInt8]) throws {
        guard !frames.isEmpty, frames.top.object, !frames.top.keyPending else { throw misuse("a key outside an object or after a key") }
        if frames.top.count > 0 { bytes.append(44) }
        if options.keyOrder == .scalar {
            let order = orders.count &- 1
            orders[order].starts.append(bytes.count); orders[order].keys.append(raw)
        }
        try newline(frames.count)
        frames.top.count = try meter.adding(.objectMembers, frames.top.count, 1)
        frames.top.keyStart = bytes.count
        frames.top.keyPending = true
    }
    @inline(__always) private mutating func endKey() {
        bytes.append(58)
        if options.indentation != nil { bytes.append(32) }
    }

    // MARK: Scalars

    /// Writes null.
    public mutating func encodeNil() throws {
        try beginValue(); bytes.append(contentsOf: [110, 117, 108, 108]); try flushIfNeeded()
    }
    /// Writes a Boolean.
    ///
    /// - Parameter value: The value to write.
    public mutating func encode(_ value: Bool) throws {
        try beginValue()
        if value { bytes.append(contentsOf: [116, 114, 117, 101]) } else { bytes.append(contentsOf: [102, 97, 108, 115, 101]) }
        try flushIfNeeded()
    }
    /// Writes a string.
    ///
    /// - Parameter value: The value to write.
    public mutating func encode(_ value: String) throws {
        try beginValue()
        try meter.require(.stringBytes, UInt64(value.utf8.count))
        try quoted(value)
        try flushIfNeeded()
    }
    private mutating func quoted(_ text: String) throws {
        let utf8 = text.utf8
        try meter.work(UInt64(utf8.count))
        try options.interoperability.admit(text: utf8, meter: &meter)
        bytes.append(34)
        let start = bytes.count
        bytes.append(contentsOf: utf8)
        let end = bytes.count, index = JSONSWAR.specialByte(bytes, from: start, end: end)
        if index < end {
            bytes.removeLast(end - index)
            for byte in utf8.dropFirst(index - start) { JSONFieldTable.appendEscaped(byte, to: &bytes) }
        }
        bytes.append(34)
    }
    /// Writes an exact number in the configured spelling.
    ///
    /// - Parameter value: The value to write.
    public mutating func encode(_ value: JSONNumber) throws {
        try beginValue(); try number(value); try flushIfNeeded()
    }
    private mutating func number(_ number: JSONNumber) throws {
        try options.interoperability.admit(number: number, meter: &meter)
        if options.numberStyle == .preserved, let lexeme = number.originalLexeme {
            try meter.work(UInt64(lexeme.utf8.count)); bytes.append(contentsOf: lexeme.utf8); return
        }
        let start = bytes.count
        number.appendNormalized(to: &bytes)
        try meter.work(UInt64(bytes.count - start))
    }
    /// Writes an integer.
    ///
    /// - Parameter value: The value to write.
    public mutating func encodeInteger<T: BinaryInteger>(_ value: T) throws {
        try beginValue()
        // Up to 19 digits go straight to the output.
        if options.interoperability.numbers == .unrestricted, let magnitude = UInt64(exactly: value.magnitude),
           magnitude < SmallDecimal.coefficientLimit {
            let start = bytes.count
            if value < 0 { bytes.append(45) }
            JSONASCIIDigits(magnitude).append(to: &bytes)
            try meter.work(UInt64(bytes.count &- start))
        } else { try number(JSONNumber(integer: value)) }
        try flushIfNeeded()
    }
    /// Writes a finite binary floating-point value with its shortest round-trip digits.
    ///
    /// - Parameter value: The value to write.
    public mutating func encodeFloatingPoint<T: BinaryFloatingPoint>(_ value: T) throws {
        guard value.isFinite else {
            guard let text = coding.nonFiniteText(value) else { throw invalidValue(value, "Nonfinite JSON number") }
            try encode(text); return
        }
        let number: JSONNumber
        // Negative zero takes the text path, as in the Codable encoder: `.preserved` writes `-0.0`.
        if T.significandBitCount == 52, !(value == 0 && value.sign == .minus),
           let small = SmallDecimal(shortest: Double(value)) {
            try beginValue(); try self.number(JSONNumber(small: small)); try flushIfNeeded(); return
        }
        else {
            let text: String
            switch T.significandBitCount {
            case 52: text = Double(value).description
            case 23: text = Float(value).description
            default: text = String(describing: value)
            }
            number = try JSONNumber.unadmitted(text, meter: &meter)
        }
        try encode(number)
    }
    /// Writes a `Double`.
    ///
    /// - Parameter value: The value to write.
    public mutating func encode(_ value: Double) throws { try encodeFloatingPoint(value) }
    /// Writes a `Float`.
    ///
    /// - Parameter value: The value to write.
    public mutating func encode(_ value: Float) throws { try encodeFloatingPoint(value) }
    /// Writes an `Int`.
    ///
    /// - Parameter value: The value to write.
    public mutating func encode(_ value: Int) throws { try encodeInteger(value) }
    /// Writes an `Int8`.
    ///
    /// - Parameter value: The value to write.
    public mutating func encode(_ value: Int8) throws { try encodeInteger(value) }
    /// Writes an `Int16`.
    ///
    /// - Parameter value: The value to write.
    public mutating func encode(_ value: Int16) throws { try encodeInteger(value) }
    /// Writes an `Int32`.
    ///
    /// - Parameter value: The value to write.
    public mutating func encode(_ value: Int32) throws { try encodeInteger(value) }
    /// Writes an `Int64`.
    ///
    /// - Parameter value: The value to write.
    public mutating func encode(_ value: Int64) throws { try encodeInteger(value) }
    /// Writes a `UInt`.
    ///
    /// - Parameter value: The value to write.
    public mutating func encode(_ value: UInt) throws { try encodeInteger(value) }
    /// Writes a `UInt8`.
    ///
    /// - Parameter value: The value to write.
    public mutating func encode(_ value: UInt8) throws { try encodeInteger(value) }
    /// Writes a `UInt16`.
    ///
    /// - Parameter value: The value to write.
    public mutating func encode(_ value: UInt16) throws { try encodeInteger(value) }
    /// Writes a `UInt32`.
    ///
    /// - Parameter value: The value to write.
    public mutating func encode(_ value: UInt32) throws { try encodeInteger(value) }
    /// Writes a `UInt64`.
    ///
    /// - Parameter value: The value to write.
    public mutating func encode(_ value: UInt64) throws { try encodeInteger(value) }

    /// Writes a `Decimal` as a JSON number, as Foundation's JSON encoder does.
    ///
    /// - Parameter value: The value to write.
    public mutating func encode(_ value: Decimal) throws {
        var decimal = value
        guard !decimal.isNaN else { throw invalidValue(decimal, "NaN Decimal") }
        try encode(try JSONNumber.parse(JSONDecimalBridge.text(&decimal), meter: &meter))
    }
    /// Writes a `URL` as its absolute string.
    ///
    /// - Parameter value: The value to write.
    public mutating func encode(_ value: URL) throws { try encode(value.absoluteString) }
    /// Writes `Data` with the configured `JSONCodingOptions.dataStrategy`.
    ///
    /// - Parameter value: The value to write.
    public mutating func encode(_ value: Data) throws {
        switch coding.dataStrategy {
        case .base64:
            let encoded = try JSONBase64.encode(value, meter: &meter)
            try meter.release(encoded.bytes)
            try encode(encoded.text)
        case .deferredToData:
            try beginArray()
            for byte in value { try encodeInteger(byte) }
            try endArray()
        case .custom(let encode, _): try self.encode(encode(value))
        }
    }
    /// Writes a `Date` with the configured `JSONCodingOptions.dateStrategy`.
    ///
    /// - Parameter value: The value to write.
    public mutating func encode(_ value: Date) throws {
        switch coding.dateStrategy {
        case .deferredToDate: try encodeFloatingPoint(value.timeIntervalSinceReferenceDate)
        case .secondsSince1970: try encodeFloatingPoint(value.timeIntervalSince1970)
        case .millisecondsSince1970: try encodeFloatingPoint(value.timeIntervalSince1970 * 1000)
        case .custom(let encode, _): try self.encode(encode(value))
        case .iso8601:
            let seconds = value.timeIntervalSince1970
            guard seconds.isFinite, seconds >= -62_167_219_200, seconds < 253_402_300_800 else {
                throw invalidValue(value, "ISO-8601 year must be 0000...9999")
            }
            try meter.retain(128); try meter.checkpoint()
            let text = value.ISO8601Format(.iso8601.year().month().day().timeZone(separator: .colon).time(includingFractionalSeconds: true))
            try meter.checkpoint(); try meter.release(128)
            try encode(text)
        }
    }
    /// Writes any `JSON` value.
    ///
    /// - Parameter value: The value to write.
    public mutating func encode(_ value: JSON) throws {
        let base = depthBase
        if frames.count > 0 && base == 0 { depthBase = frames.count }
        defer { depthBase = base }
        try writeJSON(value)
    }
    private mutating func writeJSON(_ value: JSON) throws {
        switch value {
        case .null: try encodeNil()
        case .boolean(let flag): try encode(flag)
        case .string(let text): try encode(text)
        case .number(let number): try encode(number)
        case .array(let values):
            try beginArray()
            for element in values { try writeJSON(element) }
            try endArray()
        case .object(let object):
            try beginObject()
            for member in object.members { try writeKey(member.key.string); try writeJSON(member.value) }
            try endObject()
        }
    }
    /// Writes a nested model.
    ///
    /// - Parameter value: The value to write.
    @inline(__always) public mutating func encode<T: JSONEncodable>(_ value: T) throws { try value.encode(to: &self) }
    /// Writes a type that is both `Encodable` and `JSONEncodable` through its direct conformance.
    ///
    /// - Parameter value: The value to write.
    @inline(__always) public mutating func encode<T: Encodable & JSONEncodable>(_ value: T) throws { try value.encode(to: &self) }
    /// Writes an `Encodable` value that has no `JSONEncodable` conformance through the
    /// Codable encoder, with the configured strategies, `userInfo` and coding path.
    ///
    /// - Parameter value: The value to write.
    public mutating func encode<T: Encodable>(_ value: T) throws {
        let path = codingPath
        let state = JSONCodingState(options: coding, meter: try JSONWorkMeter(limits: meter.limits, domain: .coding))
        let json: JSON
        do { json = try JSONValueEncoder.encodeBox(value, state: state).materialize(state: state) }
        catch EncodingError.invalidValue(let value, let context) {
            throw EncodingError.invalidValue(value, .init(codingPath: path + context.codingPath, debugDescription: context.debugDescription,
                                                          underlyingError: context.underlyingError))
        }
        try encode(json)
    }
}

private struct JSONEmitterFrame {
    var object: Bool
    /// Members or elements so far.
    var count: UInt64 = 0
    /// A key was written and awaits its value.
    var keyPending = false
    /// The output offset of the current member's quoted key (coding paths).
    var keyStart = 0
    init(object: Bool) { self.object = object }
}
/// Sorted key order: each member's text offset and raw key bytes.
private struct JSONEmitterOrder {
    var starts: [Int] = []
    var keys: [[UInt8]] = []
}

extension JSONWriter {
    /// Encodes a `JSONEncodable` model straight to bytes.
    ///
    /// The bytes equal those of Codable encoding with the same options; the model's
    /// own code writes each value once, without a value tree.
    /// - Returns: The complete strict UTF-8 JSON document.
    /// - Throws: `EncodingError` for values without a JSON form, resource or
    ///   configuration failures, caller errors, or cancellation.
    ///
    /// - Parameters:
    ///   - value: The model to write.
    ///   - coding: Limits (intersected with the facade's) and date and data strategies.
    public func encode<T: JSONEncodable>(_ value: T, coding: JSONCodingOptions = .init()) throws -> Data {
        Data(try JSONEmitter.encode(value, options: options, coding: coding))
    }
    /// Encodes a model that is both `Encodable` and `JSONEncodable` on the direct path.
    ///
    /// - Returns: The complete strict UTF-8 JSON document.
    /// - Throws: As the `JSONEncodable` overload.
    ///
    /// - Parameters:
    ///   - value: The model to write.
    ///   - coding: Limits (intersected with the facade's) and date and data strategies.
    public func encode<T: Encodable & JSONEncodable>(_ value: T, coding: JSONCodingOptions = .init()) throws -> Data {
        Data(try JSONEmitter.encode(value, options: options, coding: coding))
    }
    /// Encodes a `JSONEncodable` model and appends the document to a byte buffer.
    ///
    /// An empty buffer takes the bytes without a copy. The buffer is unchanged when encoding fails.
    /// - Throws: As `encode(_:coding:)`.
    ///
    /// - Parameters:
    ///   - value: The model to write.
    ///   - buffer: The bytes to append to.
    ///   - coding: Limits (intersected with the facade's) and the coding strategies.
    public func encode<T: JSONEncodable>(_ value: T, into buffer: inout [UInt8], coding: JSONCodingOptions = .init()) throws {
        JSONWriter.append(try JSONEmitter.encode(value, options: options, coding: coding), to: &buffer)
    }
    /// Encodes a model that is both `Encodable` and `JSONEncodable` on the direct path
    /// and appends the document to a byte buffer.
    ///
    /// - Throws: As `encode(_:coding:)`.
    ///
    /// - Parameters:
    ///   - value: The model to write.
    ///   - buffer: The bytes to append to.
    ///   - coding: Limits (intersected with the facade's) and the coding strategies.
    public func encode<T: Encodable & JSONEncodable>(_ value: T, into buffer: inout [UInt8], coding: JSONCodingOptions = .init()) throws {
        JSONWriter.append(try JSONEmitter.encode(value, options: options, coding: coding), to: &buffer)
    }
}
