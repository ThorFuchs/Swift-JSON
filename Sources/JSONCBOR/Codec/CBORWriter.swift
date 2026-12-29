// SPDX-License-Identifier: Apache-2.0
// Original implementation of the preferred and core deterministic encodings of RFC 8949, section 4.
import JSON
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Finite resource policy and layout for writing CBOR.
public struct CBORWritingOptions: Sendable {
    /// Finite capacities and work quotas applied to library-owned operations.
    public var limits: JSONLimits
    /// Whether to write the core deterministic encoding of RFC 8949, section 4.2.1.
    ///
    /// Map keys are sorted by their encoded bytes, and big integers that fit a plain
    /// integer become one, so that equal values give equal bytes.
    public var isDeterministic: Bool
    /// Creates the options; finite limits are checked at operation entry.
    ///
    /// - Parameters:
    ///   - limits: Finite inclusive capacities and work quotas for each call.
    ///   - isDeterministic: Whether to write the deterministic encoding.
    public init(limits: JSONLimits = .balanced, isDeterministic: Bool = false) {
        self.limits = limits; self.isDeterministic = isDeterministic
    }
}

/// Writes CBOR data items within finite limits.
///
/// Numbers, lengths and tags always take their shortest form that keeps the value, and
/// every length is definite. Map entries keep their order unless the options ask for the
/// deterministic encoding.
public struct CBORWriter: Sendable {
    /// The immutable configuration used for each invocation.
    public let options: CBORWritingOptions
    /// Creates a writer.
    ///
    /// - Parameter options: Limits and layout.
    public init(options: CBORWritingOptions = .init()) { self.options = options }
    /// Encodes one data item.
    ///
    /// - Parameter value: The data item.
    /// - Returns: The encoded bytes.
    /// - Throws: `JSONFailure` for an exceeded limit or cancellation. The deterministic
    ///   encoding also fails when two keys of a map get the same bytes, as an integer and
    ///   the same number written as a big integer do.
    public func write(_ value: CBOR) throws(JSONFailure) -> Data {
        try JSONFailure.typed {
            var meter = try JSONWorkMeter(limits: options.limits, domain: .cbor)
            return Data(try Self.bytes(value, deterministic: options.isDeterministic, meter: &meter))
        }
    }
    /// `admitted` items were charged for their nodes and text before.
    package static func bytes(_ value: CBOR, deterministic: Bool, admitted: Bool = false, meter: inout JSONWorkMeter) throws -> [UInt8] {
        var sink = CBORSink(deterministic: deterministic, admitted: admitted)
        try sink.write(value, depth: 0, meter: &meter)
        try meter.checkpoint()
        return sink.bytes
    }
}

extension CBOR {
    /// Encodes this data item.
    ///
    /// `try item.encoded()` is `CBORWriter().write(item)`.
    ///
    /// - Parameter options: Limits and layout.
    /// - Returns: The encoded bytes.
    /// - Throws: `JSONFailure` for an exceeded limit or cancellation, or for keys that
    ///   collide in the deterministic encoding.
    public func encoded(options: CBORWritingOptions = .init()) throws(JSONFailure) -> Data {
        try CBORWriter(options: options).write(self)
    }
}

/// Appends encoded items to a buffer; every byte is admitted before it is written.
struct CBORSink {
    private(set) var bytes: [UInt8] = []
    let deterministic: Bool
    let admitted: Bool
    init(deterministic: Bool, admitted: Bool) { self.deterministic = deterministic; self.admitted = admitted }

    private mutating func reserve(_ count: Int, meter: inout JSONWorkMeter) throws {
        try meter.require(.outputBytes, UInt64(bytes.count) + UInt64(count))
        try meter.work(UInt64(count)); try meter.retain(UInt64(count))
    }
    private mutating func bigEndian(_ value: UInt64, width: Int) {
        for shift in stride(from: (width - 1) * 8, through: 0, by: -8) { bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift))) }
    }
    private mutating func head(_ major: CBORMajor, _ argument: UInt64, meter: inout JSONWorkMeter) throws {
        let type = major.rawValue << 5
        let (information, width): (UInt8, Int) = switch argument {
        case 0..<24: (UInt8(argument), 0)
        case 24...0xFF: (24, 1)
        case 0x100...0xFFFF: (25, 2)
        case 0x1_0000...0xFFFF_FFFF: (26, 4)
        default: (27, 8)
        }
        try reserve(1 + width, meter: &meter)
        bytes.append(type | information)
        bigEndian(argument, width: width)
    }
    private mutating func float(_ value: Double, meter: inout JSONWorkMeter) throws {
        try reserve(9, meter: &meter)
        guard let single = CBORFloat.single(value) else { bytes.append(0xFB); bigEndian(value.bitPattern, width: 8); return }
        guard let half = CBORFloat.half(single) else { bytes.append(0xFA); bigEndian(UInt64(single), width: 4); return }
        bytes.append(0xF9); bigEndian(UInt64(half), width: 2)
    }
    private func admit(_ count: Int, key: Bool, meter: inout JSONWorkMeter) throws {
        guard !admitted else { return }
        try meter.require(key ? .keyBytes : .stringBytes, UInt64(count))
        try meter.charge(.aggregateTextBytes, UInt64(count))
    }
    // The recursion is spread over small functions: without optimization a frame holds the
    // locals of every branch, and worker threads on Apple platforms have 512 KB of stack.
    mutating func write(_ value: CBOR, depth: UInt64, key: Bool = false, meter: inout JSONWorkMeter) throws {
        try meter.work()
        if !admitted { try meter.charge(.nodes) }
        switch value {
        case .array(let items): try array(items, depth: depth + 1, meter: &meter)
        case .map(let map):
            if deterministic { try sorted(map, depth: depth + 1, meter: &meter) }
            else { try self.map(map, depth: depth + 1, meter: &meter) }
        case .tagged: try tagged(value, depth: depth + 1, meter: &meter)
        default: try leaf(value, key: key, meter: &meter)
        }
    }
    private mutating func leaf(_ value: CBOR, key: Bool, meter: inout JSONWorkMeter) throws {
        switch value {
        case .integer(let integer): try head(integer.isNegative ? .negative : .unsigned, integer.argument, meter: &meter)
        case .bytes(let content):
            try admit(content.count, key: key, meter: &meter)
            try head(.bytes, UInt64(content.count), meter: &meter)
            try reserve(content.count, meter: &meter); bytes.append(contentsOf: content)
        case .text(let text):
            let count = text.utf8.count
            try admit(count, key: key, meter: &meter)
            try head(.text, UInt64(count), meter: &meter)
            try reserve(count, meter: &meter); bytes.append(contentsOf: text.utf8)
        case .float(let value): try float(value, meter: &meter)
        // Simple values share the short heads; 32 and above take one more byte.
        case .simple(let simple): try head(.simple, UInt64(simple.rawValue), meter: &meter)
        case .array, .map, .tagged: break
        }
    }
    private mutating func array(_ items: [CBOR], depth: UInt64, meter: inout JSONWorkMeter) throws {
        try open(.array, items.count, .arrayItems, depth: depth, meter: &meter)
        for index in items.indices { try write(items[index], depth: depth, meter: &meter) }
    }
    private mutating func map(_ map: CBORMap, depth: UInt64, meter: inout JSONWorkMeter) throws {
        try open(.map, map.count, .objectMembers, depth: depth, meter: &meter)
        for index in map.entries.indices {
            try write(map.entries[index].key, depth: depth, key: true, meter: &meter)
            try write(map.entries[index].value, depth: depth, meter: &meter)
        }
    }
    private mutating func open(_ major: CBORMajor, _ count: Int, _ metric: JSONResourceMetric, depth: UInt64, meter: inout JSONWorkMeter) throws {
        try meter.require(.maxDepth, depth); try meter.require(metric, UInt64(count))
        try head(major, UInt64(count), meter: &meter)
    }
    private mutating func tagged(_ value: CBOR, depth: UInt64, meter: inout JSONWorkMeter) throws {
        try meter.require(.maxDepth, depth)
        guard case .tagged(let tag, let content) = preferred(value) else {
            // A big integer that fits a plain one.
            try leaf(preferred(value), key: false, meter: &meter); return
        }
        try head(.tag, tag.rawValue, meter: &meter)
        try write(content, depth: depth, meter: &meter)
    }
    private func preferred(_ value: CBOR) -> CBOR {
        guard deterministic, case .tagged(let tag, let content) = value else { return value }
        return CBORBignum.preferred(tag, content) ?? value
    }
    /// Writes the entries in the bytewise order of their encoded keys (section 4.2.1).
    private mutating func sorted(_ map: CBORMap, depth: UInt64, meter: inout JSONWorkMeter) throws {
        try open(.map, map.count, .objectMembers, depth: depth, meter: &meter)
        let keys = try sortedKeys(map, depth: depth, meter: &meter)
        for index in keys.indices {
            try append(keys[index].encoded, meter: &meter)
            try write(map.entries[keys[index].position].value, depth: depth, meter: &meter)
        }
    }
    private func sortedKeys(_ map: CBORMap, depth: UInt64, meter: inout JSONWorkMeter) throws -> [(encoded: [UInt8], position: Int)] {
        var keys: [(encoded: [UInt8], position: Int)] = []
        keys.reserveCapacity(map.count)
        for position in map.entries.indices {
            keys.append((try encodedKey(map.entries[position].key, depth: depth, meter: &meter), position))
        }
        try sort(&keys, meter: &meter)
        return keys
    }
    private func encodedKey(_ key: CBOR, depth: UInt64, meter: inout JSONWorkMeter) throws -> [UInt8] {
        var sink = CBORSink(deterministic: true, admitted: admitted)
        try sink.write(key, depth: depth, key: true, meter: &meter)
        return sink.bytes
    }
    private mutating func append(_ encoded: [UInt8], meter: inout JSONWorkMeter) throws {
        try reserve(encoded.count, meter: &meter); bytes.append(contentsOf: encoded)
    }
    private func sort(_ keys: inout [(encoded: [UInt8], position: Int)], meter: inout JSONWorkMeter) throws {
        // A comparison sort reads each key about log2(n) times.
        try meter.work(keys.reduce(0) { $0 + UInt64($1.encoded.count) } * UInt64(Int.bitWidth - keys.count.leadingZeroBitCount))
        keys.sort { $0.encoded.lexicographicallyPrecedes($1.encoded) }
        for index in keys.indices.dropFirst() where keys[index - 1].encoded == keys[index].encoded {
            throw JSONFailure(.syntax, code: .duplicateKey)
        }
    }
}
