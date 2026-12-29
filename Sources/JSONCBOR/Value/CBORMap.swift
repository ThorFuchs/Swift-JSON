// SPDX-License-Identifier: Apache-2.0
import JSON

/// A CBOR map: ordered entries with unique keys of any kind.
///
/// Equality ignores the order, as RFC 8949 requires. Keys are compared as `CBOR` values:
/// `1`, `1.0` and `"1"` are three keys, and so are two spellings of the same accented
/// letter. The map is a sequence of its entries. It is not a collection with integer
/// positions, because `map[3]` always means the key `3`.
public struct CBORMap: Sendable, Sequence {
    /// One key with its value.
    public struct Entry: Sendable, Hashable {
        /// The key.
        public let key: CBOR
        /// The value.
        public let value: CBOR
        /// Creates an entry.
        ///
        /// - Parameters:
        ///   - key: The key.
        ///   - value: The value.
        public init(key: CBOR, value: CBOR) { self.key = key; self.value = value }
    }
    /// The entries in their order.
    public private(set) var entries: [Entry]
    /// Positions by key, only for maps too large for a linear search.
    private var positions: [CBOR: Int]?
    package static let linearSearchLimit = 8

    /// Creates an empty map.
    public init() { entries = []; positions = nil }
    /// Creates a map from entries.
    ///
    /// - Parameter entries: The entries in order.
    /// - Throws: `JSONFailure` with the code `duplicateKey` when a key occurs twice.
    public init(_ entries: some Sequence<Entry>) throws(JSONFailure) {
        guard let map = CBORMap(unique: Array(entries)) else { throw JSONFailure(.syntax, code: .duplicateKey) }
        self = map
    }
    /// Nil when a key occurs twice.
    package init?(unique entries: [Entry]) {
        self.entries = entries
        if entries.count <= Self.linearSearchLimit {
            for index in entries.indices.dropFirst() {
                for earlier in 0..<index where entries[earlier].key == entries[index].key { return nil }
            }
            positions = nil
        } else {
            var positions: [CBOR: Int] = [:]
            positions.reserveCapacity(entries.count)
            for (index, entry) in entries.enumerated() where positions.updateValue(index, forKey: entry.key) != nil { return nil }
            self.positions = positions
        }
    }
    init(literal elements: [(CBOR, CBOR)]) {
        guard let map = CBORMap(unique: elements.map { Entry(key: $0.0, value: $0.1) }) else {
            preconditionFailure("CBOR literal contains a duplicate key")
        }
        self = map
    }
    /// The number of entries.
    public var count: Int { entries.count }
    /// Whether the map has no entries.
    public var isEmpty: Bool { entries.isEmpty }
    /// Iterates over the entries in their order.
    public func makeIterator() -> IndexingIterator<[Entry]> { entries.makeIterator() }
    private func position(of key: CBOR) -> Int? {
        if let positions { return positions[key] }
        return entries.firstIndex { $0.key == key }
    }
    /// The value for `key`, or nil when the map does not contain it.
    ///
    /// - Parameter key: The key to look up.
    public subscript(key: CBOR) -> CBOR? { position(of: key).map { entries[$0].value } }
    /// Sets the value for a key: an existing entry keeps its position, a new one goes last.
    ///
    /// - Parameters:
    ///   - value: The new value.
    ///   - key: The key.
    public mutating func updateValue(_ value: CBOR, forKey key: CBOR) {
        if let position = position(of: key) {
            entries[position] = Entry(key: entries[position].key, value: value)
        } else {
            entries.append(Entry(key: key, value: value))
            if positions != nil { positions?[key] = entries.count - 1 } else if entries.count > Self.linearSearchLimit { index() }
        }
    }
    /// Removes the entry for a key.
    ///
    /// - Parameter key: The key.
    /// - Returns: The removed value, or nil when the map did not contain the key.
    @discardableResult
    public mutating func removeValue(forKey key: CBOR) -> CBOR? {
        guard let position = position(of: key) else { return nil }
        let removed = entries.remove(at: position)
        if entries.count > Self.linearSearchLimit { index() } else { positions = nil }
        return removed.value
    }
    private mutating func index() {
        positions = Dictionary(uniqueKeysWithValues: entries.enumerated().map { ($1.key, $0) })
    }
}

extension CBORMap: Hashable {
    /// Whether two maps hold the same entries in any order.
    ///
    /// - Parameters:
    ///   - lhs: The left map.
    ///   - rhs: The right map.
    public static func == (lhs: CBORMap, rhs: CBORMap) -> Bool {
        guard lhs.count == rhs.count else { return false }
        for (index, entry) in lhs.entries.enumerated() {
            // Maps from the same source usually agree in order as well.
            if rhs.entries[index].key == entry.key {
                if rhs.entries[index].value != entry.value { return false }
            } else {
                guard let value = rhs[entry.key], value == entry.value else { return false }
            }
        }
        return true
    }
    /// Hashes the entries without regard to their order.
    ///
    /// - Parameter hasher: The caller's randomized Swift hasher.
    public func hash(into hasher: inout Hasher) {
        var combined = 0
        for entry in entries { combined ^= entry.hashValue }
        hasher.combine(entries.count); hasher.combine(combined)
    }
}

extension CBORMap: ExpressibleByDictionaryLiteral {
    /// Creates a map from a literal. A key written twice traps, like `Dictionary`.
    ///
    /// - Parameter elements: Key/value pairs in authored order.
    public init(dictionaryLiteral elements: (CBOR, CBOR)...) { self.init(literal: elements) }
}
