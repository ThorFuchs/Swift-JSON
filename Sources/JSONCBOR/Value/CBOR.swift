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
        switch (lhs, rhs) {
        case (.integer(let a), .integer(let b)): a == b
        case (.bytes(let a), .bytes(let b)): a == b
        case (.text(let a), .text(let b)): JSONKeyBytes.equal(a, b)
        case (.array(let a), .array(let b)): a == b
        case (.map(let a), .map(let b)): a == b
        case (.tagged(let a, let left), .tagged(let b, let right)): a == b && left == right
        case (.float(let a), .float(let b)): a == b || (a.isNaN && b.isNaN && a.significandBitPattern == b.significandBitPattern)
        case (.simple(let a), .simple(let b)): a == b
        default: false
        }
    }
    /// Hashes the item consistently with `==`; the result is not a persistent digest.
    ///
    /// - Parameter hasher: The caller's randomized Swift hasher.
    public func hash(into hasher: inout Hasher) {
        // Do not call Array/CBORMap/CBOR recursively here. A valid offline value
        // may be 256 levels deep and this method is also exercised by map lookup.
        // The explicit work stack preserves the kind separators and produces an
        // order-sensitive array hash without consuming the worker's small stack.
        enum Work { case value(CBOR), endArray }
        var pending: [Work] = [.value(self)]
        while let work = pending.popLast() {
            switch work {
            case .endArray:
                hasher.combine(0xFF as UInt8)
            case .value(let item):
                switch item {
                case .integer(let value): hasher.combine(0 as UInt8); hasher.combine(value)
                case .bytes(let value): hasher.combine(1 as UInt8); hasher.combine(value)
                case .text(let value):
                    // The UTF-8 bytes, because String's own hash joins canonically
                    // equivalent spellings and would let hostile keys collide.
                    hasher.combine(2 as UInt8); hasher.combine(value.utf8.count)
                    var value = value
                    value.withUTF8 { unsafe hasher.combine(bytes: UnsafeRawBufferPointer($0)) }
                case .array(let value):
                    hasher.combine(3 as UInt8); hasher.combine(value.count)
                    pending.append(.endArray)
                    for child in value.reversed() { pending.append(.value(child)) }
                case .map(let value):
                    hasher.combine(4 as UInt8); value.hash(into: &hasher)
                case .tagged(let tag, let content):
                    hasher.combine(5 as UInt8); hasher.combine(tag)
                    pending.append(.value(content))
                case .float(let value):
                    hasher.combine(6 as UInt8)
                    if value.isNaN { hasher.combine(value.significandBitPattern) } else { hasher.combine(value) }
                case .simple(let value): hasher.combine(7 as UInt8); hasher.combine(value)
                }
            }
        }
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
