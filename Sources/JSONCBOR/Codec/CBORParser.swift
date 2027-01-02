// SPDX-License-Identifier: Apache-2.0
// Original implementation of RFC 8949, sections 3 and 5.
import JSON

/// Finite resource policy and strictness for reading CBOR.
public struct CBORParsingOptions: Sendable {
    /// Finite capacities and work quotas applied to library-owned operations.
    public var limits: JSONLimits
    /// Whether to accept only the core deterministic encoding of RFC 8949, section 4.2.1:
    /// shortest forms, definite lengths and sorted map keys.
    public var requiresDeterministicEncoding: Bool
    /// Creates the options; finite limits are checked at operation entry.
    ///
    /// - Parameters:
    ///   - limits: Finite inclusive capacities and work quotas for each call.
    ///   - requiresDeterministicEncoding: Whether any other encoding is an error.
    public init(limits: JSONLimits = .balanced, requiresDeterministicEncoding: Bool = false) {
        self.limits = limits; self.requiresDeterministicEncoding = requiresDeterministicEncoding
    }
}

/// Reads CBOR data items within finite limits.
///
/// Malformed input, invalid UTF-8 and maps with a repeated key are errors. Unknown tags
/// and simple values are kept. Strings, arrays and maps of indefinite length are read and
/// become ordinary values. The nesting limit counts arrays, maps and tags.
///
/// ```swift
/// let item = try CBORParser().parse(bytes)
/// ```
public struct CBORParser: Sendable {
    /// The immutable configuration used for each invocation.
    public let options: CBORParsingOptions
    /// Creates a parser.
    ///
    /// - Parameter options: Limits and strictness.
    public init(options: CBORParsingOptions = .init()) { self.options = options }
    /// Reads exactly one data item; bytes after it are an error.
    ///
    /// - Parameter bytes: The encoded item, such as `Data`, `[UInt8]` or an `ArraySlice`.
    /// - Returns: The data item.
    /// - Throws: `JSONFailure` with the byte offset for malformed input, or for an exceeded limit or cancellation.
    public func parse(_ bytes: some Collection<UInt8>) throws(JSONFailure) -> CBOR {
        try JSONFailure.typed {
            var meter = try JSONWorkMeter(limits: options.limits, domain: .cbor)
            return try Self.parse(bytes, deterministic: options.requiresDeterministicEncoding, meter: &meter)
        }
    }
    /// Reads the first data item and reports its length, leaving any bytes after it alone.
    ///
    /// CBOR items say where they end, so formats put more data right behind them. The
    /// authenticator data of a passkey, for example, may continue after the public key.
    /// The input limit applies to all bytes passed in.
    ///
    /// - Parameter bytes: Bytes that start with an encoded item.
    /// - Returns: The data item and the number of bytes it occupies.
    /// - Throws: `JSONFailure` with the byte offset for malformed input, or for an exceeded limit or cancellation.
    public func parsePrefix(_ bytes: some Collection<UInt8>) throws(JSONFailure) -> (value: CBOR, byteCount: Int) {
        try JSONFailure.typed {
            var meter = try JSONWorkMeter(limits: options.limits, domain: .cbor)
            var reader = try CBORReader(admitting: bytes, deterministic: options.requiresDeterministicEncoding, meter: &meter)
            let value = try reader.item(meter: &meter)
            try meter.checkpoint()
            return (value, reader.offset)
        }
    }
    package static func parse(_ bytes: some Collection<UInt8>, deterministic: Bool, meter: inout JSONWorkMeter) throws -> CBOR {
        var reader = try CBORReader(admitting: bytes, deterministic: deterministic, meter: &meter)
        let value = try reader.item(meter: &meter)
        guard reader.offset == reader.bytes.count else { throw reader.failure(.trailingData, at: reader.offset) }
        try meter.checkpoint()
        return value
    }
}

extension CBOR {
    /// Reads exactly one data item.
    ///
    /// `try CBOR.parse(bytes)` is `CBORParser().parse(bytes)`.
    ///
    /// - Parameters:
    ///   - bytes: The encoded item, such as `Data`, `[UInt8]` or an `ArraySlice`.
    ///   - options: Limits and strictness.
    /// - Returns: The data item.
    /// - Throws: `JSONFailure` with the byte offset for malformed input, or for an exceeded limit or cancellation.
    public static func parse(_ bytes: some Collection<UInt8>, options: CBORParsingOptions = .init()) throws(JSONFailure) -> CBOR {
        try CBORParser(options: options).parse(bytes)
    }
}

/// Reads items with an explicit stack, so nesting never uses the call stack.
struct CBORReader {
    /// An array, a map or a tag whose content is still being read.
    private struct Frame {
        enum Kind { case array, map, tag(CBORTag) }
        let kind: Kind
        let start: Int
        /// Items still to come (two per map entry), or nil for an indefinite length.
        var remaining: UInt64?
        /// Array items, or the keys and values of a map in turn.
        var items: [CBOR] = []
        /// Where the encoded key being read starts, the key before it, and all key bytes so far.
        var itemStart = 0
        var previousKey: Range<Int>?
        var keyBytes: UInt64 = 0
        var expectsKey: Bool { if case .map = kind { return items.count & 1 == 0 }; return false }
    }
    let bytes: [UInt8]
    let deterministic: Bool
    private(set) var offset = 0

    init(admitting input: some Collection<UInt8>, deterministic: Bool, meter: inout JSONWorkMeter) throws {
        let count = UInt64(input.count)
        try meter.require(.inputBytes, count); try meter.work(count); try meter.retain(count)
        bytes = (input as? [UInt8]) ?? [UInt8](input)
        self.deterministic = deterministic
    }
    func failure(_ code: JSONFailure.Code, at offset: Int) -> JSONFailure {
        .init(.syntax, code: code, location: .init(byteOffset: UInt64(offset)))
    }
    private func requireDeterministic(_ condition: Bool, at offset: Int) throws {
        if deterministic, !condition { throw failure(.nondeterministicCBOR, at: offset) }
    }
    private mutating func byte() throws -> UInt8 {
        guard offset < bytes.count else { throw failure(.unexpectedEOF, at: bytes.count) }
        defer { offset += 1 }
        return bytes[offset]
    }
    private mutating func bigEndian(_ width: Int) throws -> UInt64 {
        guard bytes.count - offset >= width else { throw failure(.unexpectedEOF, at: bytes.count) }
        var value: UInt64 = 0
        for index in offset..<(offset + width) { value = value << 8 | UInt64(bytes[index]) }
        offset += width
        return value
    }
    /// The argument of a head, or nil for the additional information 31.
    private mutating func argument(_ information: UInt8, headAt start: Int) throws -> UInt64? {
        switch information {
        case 0..<24: return UInt64(information)
        case 24:
            let value = try bigEndian(1); try requireDeterministic(value >= 24, at: start); return value
        case 25:
            let value = try bigEndian(2); try requireDeterministic(value > 0xFF, at: start); return value
        case 26:
            let value = try bigEndian(4); try requireDeterministic(value > 0xFFFF, at: start); return value
        case 27:
            let value = try bigEndian(8); try requireDeterministic(value > 0xFFFF_FFFF, at: start); return value
        case 31: return nil
        default: throw failure(.invalidSyntax, at: start)
        }
    }
    /// The bytes of a definite string: `length` is checked before anything is copied.
    private mutating func content(_ length: UInt64) throws -> Range<Int> {
        guard length <= UInt64(bytes.count - offset) else { throw failure(.unexpectedEOF, at: bytes.count) }
        let range = offset..<(offset + Int(length))
        offset = range.upperBound
        return range
    }
    private func text(_ range: Range<Int>) throws -> String {
        guard let text = String(validating: bytes[range], as: UTF8.self) else { throw failure(.invalidUTF8, at: range.lowerBound) }
        return text
    }
    private func admitString(_ count: UInt64, key: Bool, meter: inout JSONWorkMeter) throws {
        try meter.require(key ? .keyBytes : .stringBytes, count)
        try meter.work(count); try meter.charge(.aggregateTextBytes, count); try meter.retain(count)
    }
    /// A byte or text string, joined from its chunks when the length is indefinite.
    private mutating func string(_ major: CBORMajor, length: UInt64?, headAt start: Int, key: Bool, meter: inout JSONWorkMeter) throws -> CBOR {
        if let length {
            let range = try content(length)
            try admitString(length, key: key, meter: &meter)
            return major == .bytes ? .bytes([UInt8](bytes[range])) : .text(try text(range))
        }
        try requireDeterministic(false, at: start)
        var joined: [UInt8] = [], joinedText = "", total: UInt64 = 0
        while true {
            let chunkStart = offset
            let head = try byte()
            try meter.work()
            if head == 0xFF { break }
            guard head >> 5 == major.rawValue, let length = try argument(head & 0x1F, headAt: chunkStart) else {
                throw failure(.invalidSyntax, at: chunkStart)
            }
            let range = try content(length)
            total += length
            try meter.require(key ? .keyBytes : .stringBytes, total)
            try meter.work(length); try meter.charge(.aggregateTextBytes, length); try meter.retain(length)
            if major == .bytes { joined.append(contentsOf: bytes[range]) } else { joinedText += try text(range) }
        }
        return major == .bytes ? .bytes(joined) : .text(joinedText)
    }
    private mutating func simple(_ information: UInt8, headAt start: Int) throws -> CBOR {
        switch information {
        case 0..<24: return .simple(CBORSimpleValue(rawValue: information)!)
        case 24:
            // Values below 32 have no two-byte form, not even a longer one.
            let value = try byte()
            guard value >= 32, let simple = CBORSimpleValue(rawValue: value) else { throw failure(.invalidSyntax, at: start) }
            return .simple(simple)
        case 25: return .float(CBORFloat.double(half: UInt16(try bigEndian(2))))
        case 26:
            let bits = UInt32(try bigEndian(4))
            try requireDeterministic(CBORFloat.half(bits) == nil, at: start)
            return .float(CBORFloat.double(single: bits))
        case 27:
            let value = Double(bitPattern: try bigEndian(8))
            try requireDeterministic(CBORFloat.single(value) == nil, at: start)
            return .float(value)
        default: throw failure(.invalidSyntax, at: start)
        }
    }
    /// One complete data item starting at `offset`.
    mutating func item(meter: inout JSONWorkMeter) throws -> CBOR {
        var stack: [Frame] = []
        func push(_ frame: Frame, _ stack: inout [Frame], meter: inout JSONWorkMeter) throws {
            try meter.require(.maxDepth, UInt64(stack.count) + 1)
            stack.append(frame)
        }
        while true {
            let start = offset, top = stack.count - 1
            if top >= 0 { stack[top].itemStart = start }
            var value: CBOR
            let head = try byte()
            try meter.work()
            if head == 0xFF {
                // The end of the innermost array or map, if that has an indefinite length.
                guard top >= 0, stack[top].remaining == nil, let frame = stack.popLast() else { throw failure(.invalidSyntax, at: start) }
                value = try close(frame, meter: &meter)
            } else {
                try meter.charge(.nodes); try meter.retain(JSONLogicalWeights.node)
                let major = CBORMajor(rawValue: head >> 5)!, information = head & 0x1F
                if major == .simple { value = try simple(information, headAt: start) } else {
                    let argument = try argument(information, headAt: start)
                    switch major {
                    case .unsigned, .negative:
                        guard let argument else { throw failure(.invalidSyntax, at: start) }
                        value = .integer(CBORInteger(isNegative: major == .negative, argument: argument))
                    case .bytes, .text:
                        value = try string(major, length: argument, headAt: start, key: top >= 0 && stack[top].expectsKey, meter: &meter)
                    case .array, .map:
                        try requireDeterministic(argument != nil, at: start)
                        if let argument { try admit(argument, major, meter: &meter) }
                        let frame = Frame(kind: major == .array ? .array : .map, start: start,
                                          remaining: argument.map { major == .array ? $0 : 2 * $0 })
                        try push(frame, &stack, meter: &meter)
                        guard argument == 0 else { continue }
                        value = try close(stack.removeLast(), meter: &meter)
                    default:
                        guard let argument else { throw failure(.invalidSyntax, at: start) }
                        try push(Frame(kind: .tag(CBORTag(rawValue: argument)), start: start, remaining: 1), &stack, meter: &meter)
                        continue
                    }
                }
            }
            // Hand the finished item to its container, which may finish that one too.
            while true {
                let top = stack.count - 1
                guard top >= 0 else { return value }
                if case .tag(let tag) = stack[top].kind {
                    try requireDeterministic(CBORBignum.isPreferred(tag, value), at: stack[top].start)
                    value = .tagged(tag, value); stack.removeLast(); continue
                }
                if stack[top].expectsKey { try finishKey(&stack[top], meter: &meter) }
                try meter.retain(JSONLogicalWeights.arraySlot)
                stack[top].items.append(value)
                guard let remaining = stack[top].remaining else {
                    try admitGrowth(stack[top], meter: &meter); break
                }
                stack[top].remaining = remaining - 1
                guard remaining == 1 else { break }
                value = try close(stack.removeLast(), meter: &meter)
            }
        }
    }
    /// Checks a declared count: every item takes at least one byte, so a count that the
    /// rest of the input cannot hold fails before memory is reserved for it.
    private func admit(_ count: UInt64, _ major: CBORMajor, meter: inout JSONWorkMeter) throws {
        let rest = UInt64(bytes.count - offset)
        guard count <= (major == .array ? rest : rest / 2) else { throw failure(.unexpectedEOF, at: bytes.count) }
        try meter.require(major == .array ? .arrayItems : .objectMembers, count)
    }
    private func admitGrowth(_ frame: Frame, meter: inout JSONWorkMeter) throws {
        if case .array = frame.kind { try meter.require(.arrayItems, UInt64(frame.items.count)) }
        else { try meter.require(.objectMembers, UInt64(frame.items.count + 1) / 2) }
    }
    /// Notes the encoded bytes of a key that just ended, and checks its order.
    private func finishKey(_ frame: inout Frame, meter: inout JSONWorkMeter) throws {
        let key = frame.itemStart..<offset
        frame.keyBytes += UInt64(key.count)
        if deterministic {
            if let previous = frame.previousKey {
                try meter.work(UInt64(min(previous.count, key.count)))
                guard bytes[previous].lexicographicallyPrecedes(bytes[key]) else {
                    throw failure(bytes[previous] == bytes[key] ? .duplicateKey : .nondeterministicCBOR, at: key.lowerBound)
                }
            }
            frame.previousKey = key
        }
    }
    private func close(_ frame: Frame, meter: inout JSONWorkMeter) throws -> CBOR {
        guard case .map = frame.kind else { return .array(frame.items) }
        guard frame.items.count & 1 == 0 else { throw failure(.invalidSyntax, at: offset - 1) }
        let count = frame.items.count / 2
        // Comparing keys pairwise, or hashing each and comparing on a match, touches at
        // most this many key bytes.
        let factor = UInt64(count <= CBORMap.linearSearchLimit ? count : 2)
        try meter.work(frame.keyBytes * factor)
        if count > CBORMap.linearSearchLimit { try meter.retain(UInt64(count) * JSONLogicalWeights.indexSlot) }
        var entries: [CBORMap.Entry] = []
        entries.reserveCapacity(count)
        for index in 0..<count { entries.append(.init(key: frame.items[2 * index], value: frame.items[2 * index + 1])) }
        guard let map = CBORMap(unique: entries) else { throw failure(.duplicateKey, at: frame.start) }
        return .map(map)
    }
}
