// SPDX-License-Identifier: Apache-2.0
/// The member names of one model type, built once and matched against raw key bytes
/// without building strings.
///
/// Generated `JSONDecodable` code keeps one table in a `static let` and asks
/// ``JSONReader/nextField(in:_:)`` for the field index of each member. Matching is
/// exact on Unicode scalars (the decoded key bytes), like the Codable path's key lookup.
/// The field after the last matched one is tried first, so members in declaration
/// order cost one comparison each; any other order takes one hash probe.
public final class JSONFieldTable: Sendable {
    let names: [String]
    let keys: [[UInt8]]
    /// Each name as a JSON string token (quoted and escaped), for writing.
    let quotedKeys: [[UInt8]]
    /// Whether each quoted name has no escapes, so its bytes can be matched in the input.
    let plainKeys: [Bool]
    private let slots: [Int32]
    private let mask: Int

    /// Creates a table for these member names; a field's index is its position.
    ///
    /// - Parameter names: The JSON member names, without duplicates.
    public init(_ names: [String]) {
        precondition(Set(names).count == names.count, "JSONFieldTable names must be distinct")
        self.names = names
        keys = names.map { Array($0.utf8) }
        quotedKeys = keys.map { key in
            var quoted: [UInt8] = [34]
            for byte in key { Self.appendEscaped(byte, to: &quoted) }
            quoted.append(34)
            return quoted
        }
        plainKeys = zip(keys, quotedKeys).map { $0.count + 2 == $1.count }
        var capacity = 8
        while capacity < keys.count * 2 { capacity <<= 1 }
        var slots = [Int32](repeating: -1, count: capacity)
        for (index, key) in keys.enumerated() {
            var slot = Int(truncatingIfNeeded: JSONKeyBytes.hash(key, 0, key.count)) & (capacity - 1)
            while slots[slot] >= 0 { slot = (slot + 1) & (capacity - 1) }
            slots[slot] = Int32(index)
        }
        self.slots = slots; mask = capacity - 1
    }

    /// Appends one UTF-8 byte of string content with JSON escaping, as the writer escapes.
    @inline(__always) static func appendEscaped(_ byte: UInt8, to bytes: inout [UInt8]) {
        switch byte {
        case 34, 92: bytes.append(92); bytes.append(byte)
        case 0...31: bytes.append(contentsOf: [92, 117, 48, 48, hex[Int(byte >> 4)], hex[Int(byte & 15)]])
        default: bytes.append(byte)
        }
    }
    private static let hex: [UInt8] = Array("0123456789abcdef".utf8)

    /// The number of fields.
    public var count: Int { keys.count }

    @inline(__always) private func matches(_ field: Int, _ bytes: [UInt8], _ start: Int, _ count: Int) -> Bool {
        let key = keys[field]
        guard key.count == count else { return false }
        var index = 0
        while index < count { if key[index] != bytes[start &+ index] { return false }; index &+= 1 }
        return true
    }

    /// The field spelled by `count` key bytes at `start`, trying `expected` first;
    /// nil for a name outside the table.
    @inline(__always) func field(_ bytes: [UInt8], _ start: Int, _ count: Int, expected: Int) -> Int? {
        if expected < keys.count && matches(expected, bytes, start, count) { return expected }
        var slot = Int(truncatingIfNeeded: JSONKeyBytes.hash(bytes, start, count)) & mask
        while case let candidate = Int(slots[slot]), candidate >= 0 {
            if matches(candidate, bytes, start, count) { return candidate }
            slot = (slot + 1) & mask
        }
        return nil
    }
}

/// The members already seen in one object being decoded by generated code: strict
/// duplicate rejection for known fields without hashing their keys.
public struct JSONObjectState: Sendable {
    var seen: UInt64 = 0
    var more: [UInt64] = []
    var expected = 0
    /// Creates the state of an object that has no members yet.
    public init() {}

    /// Records `field`; false when the object already had it.
    @inline(__always) mutating func insert(_ field: Int) -> Bool {
        if field < 64 {
            let bit: UInt64 = 1 << UInt64(field)
            guard seen & bit == 0 else { return false }
            seen |= bit; return true
        }
        let word = (field >> 6) - 1, bit: UInt64 = 1 << UInt64(field & 63)
        if more.count <= word { more.append(contentsOf: repeatElement(0, count: word + 1 - more.count)) }
        guard more[word] & bit == 0 else { return false }
        more[word] |= bit; return true
    }
}
