// SPDX-License-Identifier: Apache-2.0
// Original implementation of the generic data model of RFC 8949, section 2.
import JSON

/// One CBOR data item, as RFC 8949 describes it.
///
/// `CBOR` keeps what `JSON` cannot hold: byte strings, tags, `undefined`, NaN and map
/// keys that are not text. Reading and writing keeps every value and every tag; only the
/// chosen width of numbers and lengths is not part of the value.
///
/// ```swift
/// let key: CBOR = [1: 2, 3: -7, -1: 1, -2: .bytes(x), -3: .bytes(y)]
/// key[3]          // -7
/// ```
///
/// Integers, big integers, decimal fractions and floating-point values are different
/// kinds of data items, and equality keeps them apart as the RFC asks: `1` and `1.0`
/// are not equal. Use ``number`` to read any of them as an exact decimal.
///
/// The cases are complete for RFC 8949. CBOR grows through tags and simple values,
/// which are both kept as they are, so no further case is needed.
public enum CBOR: Sendable {
    /// An integer from -2^64 through 2^64 - 1.
    case integer(CBORInteger)
    /// A byte string.
    case bytes([UInt8])
    /// UTF-8 text, compared byte by byte without Unicode normalization.
    case text(String)
    /// An ordered array.
    case array([CBOR])
    /// A map with keys of any kind.
    case map(CBORMap)
    /// A data item with a tag that says how to read it.
    indirect case tagged(CBORTag, CBOR)
    /// A floating-point value; NaN and infinities included.
    case float(Double)
    /// `false`, `true`, `null`, `undefined` or another simple value.
    case simple(CBORSimpleValue)
}

extension CBOR {
    /// The simple value `null`.
    public static var null: CBOR { .simple(.null) }
    /// The simple value `undefined`.
    public static var undefined: CBOR { .simple(.undefined) }
    /// The simple value `true` or `false`.
    ///
    /// - Parameter value: The Boolean value.
    public static func boolean(_ value: Bool) -> CBOR { .simple(value ? .true : .false) }
    /// The integer when this is one, else nil; big integers are tagged byte strings.
    public var integerValue: CBORInteger? { if case .integer(let value) = self { return value }; return nil }
    /// The bytes when this is a byte string, else nil.
    public var bytesValue: [UInt8]? { if case .bytes(let value) = self { return value }; return nil }
    /// The text when this is a text string, else nil.
    public var textValue: String? { if case .text(let value) = self { return value }; return nil }
    /// The items when this is an array, else nil.
    public var arrayValue: [CBOR]? { if case .array(let value) = self { return value }; return nil }
    /// The map when this is one, else nil.
    public var mapValue: CBORMap? { if case .map(let value) = self { return value }; return nil }
    /// The floating-point value when this is one, else nil; integers are not converted.
    public var floatValue: Double? { if case .float(let value) = self { return value }; return nil }
    /// The Boolean value when this is `true` or `false`, else nil.
    public var booleanValue: Bool? {
        if case .simple(.true) = self { return true }
        if case .simple(.false) = self { return false }
        return nil
    }
    /// Whether this is the simple value `null`.
    public var isNull: Bool { if case .simple(.null) = self { return true }; return false }
    /// This item without its outer tags.
    public var untagged: CBOR {
        var item = self
        while case .tagged(_, let content) = item { item = content }
        return item
    }
    /// The value for `key` when this is a map that contains it.
    ///
    /// ```swift
    /// let algorithm = key[3]
    /// let format = attestation["fmt"]?.textValue
    /// ```
    ///
    /// The key is a map key, never an array position: use ``arrayValue`` for those.
    ///
    /// - Parameter key: The key, compared as ``CBORMap`` compares keys.
    public subscript(key: CBOR) -> CBOR? { mapValue?[key] }
}

extension CBOR: Hashable {
    /// Compares two data items by the key equivalence of RFC 8949, section 5.6.1.
    ///
    /// Different kinds are never equal, so `1` differs from `1.0`. Text is compared byte
    /// by byte, maps without regard to order, `-0.0` equals `0.0`, and NaN equals NaN with
    /// the same payload.
    ///
    /// - Parameters:
    ///   - lhs: The left item.
    ///   - rhs: The right item.
    public static func == (lhs: CBOR, rhs: CBOR) -> Bool {
        if let result = scalarEquality(lhs, rhs) { return result }

        // A map can contain maps as keys, not only as values. Match keys with
        // continuations on the same work stack instead of re-entering == via
        // CBORMap's lookup. For large reordered maps, hash only to select
        // candidates; a complete key comparison always decides a match.
        struct MapCursor {
            let left: [CBORMap.Entry]
            let right: [CBORMap.Entry]
            var index = 0
            var lookup: [Int: [Int]]? = nil
        }
        enum Work {
            case pair(CBOR, CBOR)
            case array([CBOR], [CBOR], Int)
            case map(MapCursor)
            case alignedKey(MapCursor)
            case candidate(MapCursor, [Int]?, Int)
            case checkedCandidate(MapCursor, [Int]?, Int)
        }

        var pending: [Work] = [.pair(lhs, rhs)]
        var equal = true
        while let work = pending.popLast() {
            switch work {
            case .pair(let left, let right):
                if let result = scalarEquality(left, right) { equal = result; continue }
                switch (left, right) {
                case (.array(let a), .array(let b)):
                    equal = a.count == b.count
                    if equal { pending.append(.array(a, b, 0)) }
                case (.map(let a), .map(let b)):
                    equal = a.count == b.count
                    if equal { pending.append(.map(MapCursor(left: a.entries, right: b.entries))) }
                case (.tagged(let a, let contentA), .tagged(let b, let contentB)):
                    equal = a == b
                    if equal { pending.append(.pair(contentA, contentB)) }
                default: equal = false
                }
            case .array(let a, let b, let index):
                guard equal, index < a.count else { continue }
                pending.append(.array(a, b, index + 1))
                pending.append(.pair(a[index], b[index]))
            case .map(let cursor):
                guard equal, cursor.index < cursor.left.count else { continue }
                pending.append(.alignedKey(cursor))
                pending.append(.pair(cursor.left[cursor.index].key, cursor.right[cursor.index].key))
            case .alignedKey(var cursor):
                if equal {
                    let index = cursor.index
                    cursor.index += 1
                    pending.append(.map(cursor))
                    pending.append(.pair(cursor.left[index].value, cursor.right[index].value))
                } else {
                    if cursor.right.count > CBORMap.linearSearchLimit, cursor.lookup == nil {
                        var lookup: [Int: [Int]] = [:]
                        lookup.reserveCapacity(cursor.right.count)
                        for (index, entry) in cursor.right.enumerated() {
                            lookup[entry.key.hashValue, default: []].append(index)
                        }
                        cursor.lookup = lookup
                    }
                    // Nil selects a linear scan for small maps; an empty bucket
                    // in a large map means there is no candidate at all.
                    let candidates: [Int]?
                    if let lookup = cursor.lookup {
                        candidates = lookup[cursor.left[cursor.index].key.hashValue] ?? []
                    } else { candidates = nil }
                    pending.append(.candidate(cursor, candidates, 0))
                }
            case .candidate(let cursor, let candidates, var offset):
                let count = candidates?.count ?? cursor.right.count
                // The aligned key was already compared and did not match.
                while offset < count, (candidates?[offset] ?? offset) == cursor.index { offset += 1 }
                guard offset < count else { equal = false; continue }
                let index = candidates?[offset] ?? offset
                pending.append(.checkedCandidate(cursor, candidates, offset))
                pending.append(.pair(cursor.left[cursor.index].key, cursor.right[index].key))
            case .checkedCandidate(var cursor, let candidates, let offset):
                if equal {
                    let index = cursor.index
                    cursor.index += 1
                    pending.append(.map(cursor))
                    pending.append(.pair(cursor.left[index].value, cursor.right[candidates?[offset] ?? offset].value))
                } else {
                    pending.append(.candidate(cursor, candidates, offset + 1))
                }
            }
        }
        return equal
    }
    /// Scalars and unlike kinds do not need a traversal allocation.
    private static func scalarEquality(_ lhs: CBOR, _ rhs: CBOR) -> Bool? {
        switch (lhs, rhs) {
        case (.integer(let a), .integer(let b)): a == b
        case (.bytes(let a), .bytes(let b)): a == b
        case (.text(let a), .text(let b)): JSONKeyBytes.equal(a, b)
        case (.float(let a), .float(let b)): a == b || (a.isNaN && b.isNaN && a.significandBitPattern == b.significandBitPattern)
        case (.simple(let a), .simple(let b)): a == b
        case (.array, .array), (.map, .map), (.tagged, .tagged): nil
        default: false
        }
    }
    /// Hashes the item consistently with `==`; the result is not a persistent digest.
    ///
    /// - Parameter hasher: The caller's randomized Swift hasher.
    public func hash(into hasher: inout Hasher) {
        if Self.hashScalar(self, into: &hasher) { return }

        // Hash through an explicit work stack. Hash each component with Swift's
        // randomized Hasher, rather than a deterministic digest of hostile keys.
        // Entry digests are folded commutatively for order-independent maps.
        enum Work {
            case value(CBOR)
            case array(Int)
            case map(Int)
            case mapEntry
            case tag(CBORTag)
        }
        var pending: [Work] = [.value(self)]
        var values: [Int] = []
        values.reserveCapacity(16)
        while let work = pending.popLast() {
            var component = Hasher()
            switch work {
            case .value(let item):
                if Self.hashScalar(item, into: &component) {
                    values.append(component.finalize())
                    continue
                }
                switch item {
                case .array(let value):
                    pending.append(.array(value.count))
                    for child in value.reversed() { pending.append(.value(child)) }
                case .map(let value):
                    pending.append(.map(value.entries.count))
                    for entry in value.entries.reversed() {
                        pending.append(.mapEntry)
                        pending.append(.value(entry.value))
                        pending.append(.value(entry.key))
                    }
                case .tagged(let tag, let content):
                    pending.append(.tag(tag))
                    pending.append(.value(content))
                default: preconditionFailure("Scalar handled above")
                }
                continue
            case .array(let count):
                component.combine(3 as UInt8); component.combine(count)
                for index in values.count - count..<values.count { component.combine(values[index]) }
                values.removeLast(count)
            case .map(let count):
                var combined = 0
                for _ in 0..<count { combined ^= values.removeLast() }
                component.combine(4 as UInt8); component.combine(count); component.combine(combined)
            case .mapEntry:
                let value = values.removeLast(), key = values.removeLast()
                component.combine(8 as UInt8); component.combine(key); component.combine(value)
            case .tag(let tag):
                component.combine(5 as UInt8); component.combine(tag); component.combine(values.removeLast())
            }
            values.append(component.finalize())
        }
        hasher.combine(values[0])
    }
    /// Keeps the ordinary scalar map-key path allocation-free and randomized.
    private static func hashScalar(_ item: CBOR, into hasher: inout Hasher) -> Bool {
        switch item {
        case .integer(let value): hasher.combine(0 as UInt8); hasher.combine(value)
        case .bytes(let value): hasher.combine(1 as UInt8); hasher.combine(value)
        case .text(let value):
            hasher.combine(2 as UInt8); hasher.combine(value.utf8.count)
            var value = value
            value.withUTF8 { unsafe hasher.combine(bytes: UnsafeRawBufferPointer($0)) }
        case .float(let value):
            hasher.combine(6 as UInt8)
            if value.isNaN { hasher.combine(value.significandBitPattern) } else { hasher.combine(value) }
        case .simple(let value): hasher.combine(7 as UInt8); hasher.combine(value)
        case .array, .map, .tagged: return false
        }
        return true
    }
}

extension CBOR: ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral, ExpressibleByStringLiteral,
                ExpressibleByBooleanLiteral, ExpressibleByNilLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    /// Creates an integer from a literal.
    ///
    /// - Parameter value: The literal.
    public init(integerLiteral value: Int64) { self = .integer(CBORInteger(value)) }
    /// Creates a floating-point value from a literal.
    ///
    /// - Parameter value: The literal.
    public init(floatLiteral value: Double) { self = .float(value) }
    /// Creates text from a literal.
    ///
    /// - Parameter value: The literal.
    public init(stringLiteral value: String) { self = .text(value) }
    /// Creates `true` or `false` from a literal.
    ///
    /// - Parameter value: The literal.
    public init(booleanLiteral value: Bool) { self = .boolean(value) }
    /// Creates `null` from a `nil` literal.
    ///
    /// - Parameter nilLiteral: The literal.
    public init(nilLiteral: ()) { self = .null }
    /// Creates an array from a literal.
    ///
    /// - Parameter elements: The items in order.
    public init(arrayLiteral elements: CBOR...) { self = .array(elements) }
    /// Creates a map from a literal. A key written twice traps, like `Dictionary`.
    ///
    /// - Parameter elements: Key/value pairs in authored order.
    public init(dictionaryLiteral elements: (CBOR, CBOR)...) { self = .map(CBORMap(literal: elements)) }
}
