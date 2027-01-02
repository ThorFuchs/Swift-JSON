// SPDX-License-Identifier: Apache-2.0

// Everyday value syntax: dictionary literals, subscripts, descriptions,
// number ordering and plain Int/Double reads. These are trusted, unmetered
// conveniences for authored code; bounded operations remain the boundary for
// untrusted input. They cannot throw, so they ignore task cancellation: a cancelled
// task gets the same values as any other.

extension JSONObject: ExpressibleByDictionaryLiteral {
    /// Builds an ordered object from a trusted dictionary literal.
    ///
    /// ```swift
    /// let user: JSONObject = ["name": "Ada", "tags": ["math", "engines"]]
    /// ```
    ///
    /// Members keep the literal's order. Like `Dictionary`, a key written twice is
    /// a programmer error and traps.
    ///
    /// - Parameters:
    ///   - elements: Key/value pairs in authored order.
    // Disfavored so that `JSONObject()` keeps meaning the checked empty initializer.
    @_disfavoredOverload
    public init(dictionaryLiteral elements: (String, JSON)...) { self.init(literalMembers: elements) }
}

extension JSON: ExpressibleByDictionaryLiteral {
    /// Builds an object from a trusted dictionary literal.
    ///
    /// ```swift
    /// let user: JSON = ["name": "Ada", "age": 36, "admin": true, "tags": ["math"]]
    /// ```
    ///
    /// Members keep the literal's order. A key written twice traps, like `Dictionary`.
    ///
    /// - Parameters:
    ///   - elements: Key/value pairs in authored order.
    public init(dictionaryLiteral elements: (String, JSON)...) {
        self = .object(JSONObject(literalMembers: elements))
    }
}

extension JSONObject {
    package init(literalMembers elements: [(String, JSON)]) {
        do {
            var meter = JSONWorkMeter(convenience: .core)
            self = try Self.indexed(
                admitted: elements.map { JSONMember(JSONKey($0.0), value: $0.1) }, meter: &meter)
        } catch let failure as JSONFailure where failure.code == .duplicateKey {
            preconditionFailure("JSON literal contains a duplicate key")
        } catch {
            preconditionFailure("JSON literal exceeds offline limits: \(error)")
        }
    }
}

extension JSON {
    /// The member value for `key` when this is an object that contains it.
    ///
    /// ```swift
    /// let city = json["address"]?["city"]?.stringValue
    /// ```
    ///
    /// Returns nil for a missing key and for non-objects; a present JSON null is `.null`.
    /// Use ``presence(of:limits:)`` when absent and null must be told apart explicitly.
    ///
    /// - Parameters:
    ///   - key: The exact member name, compared by decoded Unicode scalars.
    public subscript(key: String) -> JSON? { objectValue?[key] }

    /// The element at `index` when this is an array and the index is in range.
    ///
    /// - Parameters:
    ///   - index: A zero-based position; negative or out-of-range positions return nil.
    public subscript(index: Int) -> JSON? {
        guard let array = arrayValue, array.indices.contains(index) else { return nil }
        return array[index]
    }

    /// The value selected by an RFC 6901 pointer, or nil when nothing is there.
    ///
    /// ```swift
    /// let first = json[pointer: "/items/0/name"]
    /// ```
    ///
    /// - Parameters:
    ///   - pointer: The pointer to resolve; `""` selects this value.
    public subscript(pointer pointer: JSONPointer) -> JSON? {
        var meter = JSONWorkMeter(convenience: .core)
        return (try? pointer.resolveIfPresent(in: self, meter: &meter)) ?? nil
    }

    /// The number as an `Int` when it is an integer that fits exactly; otherwise nil.
    public var intValue: Int? {
        guard let number = numberValue else { return nil }
        var meter = JSONWorkMeter(convenience: .core)
        return try? number.integer(as: Int.self, meter: &meter)
    }

    /// The number as the nearest finite `Double`; nil for non-numbers and overflow.
    ///
    /// `0.1` reads as `0.1` with ordinary binary rounding. Use
    /// `JSONNumber.doubleValue(policy: .exact)` when rounding must be rejected.
    public var doubleValue: Double? {
        guard let number = numberValue else { return nil }
        var meter = JSONWorkMeter(convenience: .core)
        return try? number.doubleValue(policy: .rounded, meter: &meter)
    }
}

extension JSON: CustomStringConvertible {
    /// Compact JSON text with insertion order and the exact numeric spelling.
    public var description: String {
        do {
            var meter = JSONWorkMeter(convenience: .writing)
            return try JSONWriter(options: .init(limits: .offline, numberStyle: .preserved)).writeString(self, meter: &meter)
        } catch {
            return "<JSON not writable: \(error)>"
        }
    }
}

extension JSONObject: CustomStringConvertible {
    /// Compact JSON object text with insertion order and the exact numeric spelling.
    public var description: String { JSON.object(self).description }
}

extension JSONNumber: CustomStringConvertible {
    /// The exact number, in its original spelling when it has one.
    public var description: String {
        var meter = JSONWorkMeter(convenience: .core)
        return (try? numericText(style: .preserved, meter: &meter)) ?? "<JSONNumber>"
    }
}

extension JSONPointer: CustomStringConvertible {
    /// The RFC 6901 pointer text; `""` selects the root.
    public var description: String { string }
}

extension JSONPointer: ExpressibleByStringLiteral {
    /// Parses a pointer written in source, such as `"/items/0"`.
    ///
    /// Like `URL(string:)!` for a static string, malformed literal text is a
    /// programmer error and traps. Use ``init(parsing:limits:)`` for runtime text.
    ///
    /// - Parameters:
    ///   - value: RFC 6901 pointer text.
    public init(stringLiteral value: String) {
        var meter = JSONWorkMeter(convenience: .pointer)
        do { self = try JSONPointer.parse(value, meter: &meter) }
        catch { preconditionFailure("Invalid JSON Pointer literal \"\(value)\": \(error)") }
    }
}

extension JSONNumber: Comparable {
    /// Orders numbers by exact decimal value; `1.0`, `1` and `1e0` compare equal.
    ///
    /// - Parameters:
    ///   - lhs: The first number.
    ///   - rhs: The second number.
    /// - Returns: Whether `lhs` is mathematically smaller than `rhs`.
    public static func < (lhs: JSONNumber, rhs: JSONNumber) -> Bool {
        let a = lhs.components, b = rhs.components
        if a.isZero && b.isZero { return false }
        if a.negative != b.negative { return a.negative }
        if a.isZero { return !b.negative }
        if b.isZero { return a.negative }
        // Both nonzero with the same sign: compare magnitudes.
        let aOrder = Int128(a.exponent) + Int128(a.digits.count)
        let bOrder = Int128(b.exponent) + Int128(b.digits.count)
        var magnitudeLess: Bool? = nil
        if aOrder != bOrder {
            magnitudeLess = aOrder < bOrder
        } else {
            for index in 0..<max(a.digits.count, b.digits.count) {
                let l = index < a.digits.count ? a.digits[index] : 0
                let r = index < b.digits.count ? b.digits[index] : 0
                if l != r { magnitudeLess = l < r; break }
            }
        }
        guard let magnitudeLess else { return false }
        return a.negative ? !magnitudeLess : magnitudeLess
    }
}
