// SPDX-License-Identifier: Apache-2.0
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
/// Member lookup of one large object entry: open addressing over the members' key
/// hashes, probed in document order for equal hashes.
package final class JSONTapeMemberIndex {
    private let slots: [Int]
    private let mask: Int
    init(tape: JSONTape, object: Int) {
        var capacity = 32
        while capacity < tape.count(object) * 2 { capacity <<= 1 }
        var slots = [Int](repeating: 0, count: capacity)
        let mask = capacity - 1
        var child = object + 1
        let end = tape.end(object)
        while child < end {
            var slot = Int(tape.keyHash(child)) & mask
            while slots[slot] != 0 { slot = (slot + 1) & mask }
            slots[slot] = child + 1
            child = tape.end(child + 1)
        }
        self.slots = slots; self.mask = mask
    }
    /// The first key entry spelled exactly `key`, one work unit per compared entry.
    func find(_ key: JSONTapeKey, in tape: JSONTape, meter: inout JSONWorkMeter) throws -> Int? {
        var slot = Int(key.hash) & mask
        while slots[slot] != 0 {
            let candidate = slots[slot] - 1
            try meter.work()
            if try tape.matches(candidate, key, meter: &meter) { return candidate }
            slot = (slot + 1) & mask
        }
        return nil
    }
}
struct JSONKeyedDecodingContainer<Key: CodingKey>: KeyedDecodingContainerProtocol {
    let decoder: JSONNativeDecoder
    init(decoder: JSONNativeDecoder) { self.decoder = decoder }
    var codingPath: [any CodingKey] { decoder.codingPath }
    var allKeys: [Key] {
        var keys: [Key] = []
        decoder.state.latch {
            let tape = decoder.tape
            var child = decoder.node + 1
            let end = tape.end(decoder.node)
            while child < end {
                try decoder.state.meter.work(); try decoder.state.meter.retain(16)
                let spelled = tape.string(child)
                let text = decoder.state.plainKeys || Key.self == JSONVerbatimKey.self ? spelled : try decoder.state.options.modelName(spelled, meter: &decoder.state.meter)
                if let key = Key(stringValue: text) {
                    try decoder.state.meter.work(UInt64(key.stringValue.utf8.count))
                    guard key.stringValue.utf8.elementsEqual(text.utf8) else {
                        throw DecodingError.dataCorrupted(.init(codingPath: codingPath,
                            debugDescription: "CodingKey projection changes the exact JSON member spelling"))
                    }
                    keys.append(key)
                }
                child = tape.end(child + 1)
            }
        }
        return keys
    }
    /// The value entry of the member spelled exactly `key`.
    private func find(_ text: String) throws -> Int? {
        let tape = decoder.tape
        // Models usually read members in document order: try the member after the last
        // one found first, then scan on from it and wrap around to the members before it.
        let first = decoder.node + 1, end = tape.end(decoder.node)
        let resume = decoder.memberHint > first && decoder.memberHint < end ? decoder.memberHint : first
        if resume < end {
            try decoder.state.meter.work()
            if try tape.spells(resume, text, meter: &decoder.state.meter) { decoder.memberHint = tape.end(resume + 1); return resume + 1 }
        }
        let key = try JSONTapeKey(text, meter: &decoder.state.meter)
        if tape.count(decoder.node) > 16 {
            if decoder.memberIndex == nil { decoder.memberIndex = JSONTapeMemberIndex(tape: tape, object: decoder.node) }
            guard let found = try decoder.memberIndex?.find(key, in: tape, meter: &decoder.state.meter) else { return nil }
            decoder.memberHint = tape.end(found + 1)
            return found + 1
        }
        var child = resume < end ? tape.end(resume + 1) : resume, stop = end
        while true {
            while child < stop {
                try decoder.state.meter.work()
                let next = tape.end(child + 1)
                if try tape.matches(child, key, meter: &decoder.state.meter) { decoder.memberHint = next; return child + 1 }
                child = next
            }
            guard stop == end, resume > first else { return nil }
            child = first; stop = resume
        }
    }
    /// The value entry for `key` under the key strategy. A miss under a converting
    /// strategy also checks each member's converted name, so every key `allKeys`
    /// lists is found even where the two conversions are not inverse (`a__b`).
    private func lookup(_ key: some CodingKey) throws -> Int? {
        if decoder.state.plainKeys || key is JSONVerbatimKey { return try find(key.stringValue) }
        if let found = try find(decoder.state.jsonName(key)) { return found }
        let tape = decoder.tape
        var child = decoder.node + 1
        let end = tape.end(decoder.node)
        while child < end {
            try decoder.state.meter.work()
            if try decoder.state.options.modelName(tape.string(child), meter: &decoder.state.meter) == key.stringValue { return child + 1 }
            child = tape.end(child + 1)
        }
        return nil
    }
    func contains(_ key: Key) -> Bool {
        var result = false
        decoder.state.latch { result = try lookup(key) != nil }
        return result
    }
    /// The member value for `key`, after the checks a child decoder makes; nil when absent.
    private func present(_ key: some CodingKey) throws -> Int? {
        try decoder.state.check()
        guard let value = try lookup(key) else { return nil }
        try decoder.admitChild(checked: true)
        return value
    }
    private func member(_ key: some CodingKey) throws -> Int {
        guard let value = try present(key) else {
            throw DecodingError.keyNotFound(key, .init(codingPath: codingPath, debugDescription: "Required JSON member absent"))
        }
        return value
    }
    /// The member value for `key`; nil when it is absent or null, in one lookup.
    private func presentValue(_ key: Key) throws -> Int? {
        guard let value = try present(key), decoder.tape.kind(value) != .null else { return nil }
        return value
    }
    private func child(_ key: some CodingKey) throws -> JSONNativeDecoder {
        try decoder.child(member(key), key: .key(key))
    }
    func decodeNil(forKey key: Key) throws -> Bool { try decoder.tape.kind(member(key)) == .null }
    func decode(_ type: Bool.Type, forKey key: Key) throws -> Bool {
        try JSONNativeDecoder.boolean(at: member(key), tape: decoder.tape, path: { decoder.path(appending: .key(key)) })
    }
    func decode(_ type: String.Type, forKey key: Key) throws -> String {
        try JSONNativeDecoder.string(at: member(key), tape: decoder.tape, path: { decoder.path(appending: .key(key)) })
    }
    func decode(_ type: Double.Type, forKey key: Key) throws -> Double {
        try JSONNativeDecoder.floating(type, at: member(key), tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .key(key)) })
    }
    func decode(_ type: Float.Type, forKey key: Key) throws -> Float {
        try JSONNativeDecoder.floating(type, at: member(key), tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .key(key)) })
    }
    func decode(_ type: Int.Type, forKey key: Key) throws -> Int {
        try JSONNativeDecoder.integer(type, at: member(key), tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .key(key)) })
    }
    func decode(_ type: Int32.Type, forKey key: Key) throws -> Int32 {
        try JSONNativeDecoder.integer(type, at: member(key), tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .key(key)) })
    }
    func decode(_ type: Int64.Type, forKey key: Key) throws -> Int64 {
        try JSONNativeDecoder.integer(type, at: member(key), tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .key(key)) })
    }
    func decode(_ type: UInt64.Type, forKey key: Key) throws -> UInt64 {
        try JSONNativeDecoder.integer(type, at: member(key), tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .key(key)) })
    }
    func decode(_ type: Int8.Type, forKey key: Key) throws -> Int8 {
        try JSONNativeDecoder.integer(type, at: member(key), tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .key(key)) })
    }
    func decode(_ type: Int16.Type, forKey key: Key) throws -> Int16 {
        try JSONNativeDecoder.integer(type, at: member(key), tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .key(key)) })
    }
    func decode(_ type: UInt.Type, forKey key: Key) throws -> UInt {
        try JSONNativeDecoder.integer(type, at: member(key), tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .key(key)) })
    }
    func decode(_ type: UInt8.Type, forKey key: Key) throws -> UInt8 {
        try JSONNativeDecoder.integer(type, at: member(key), tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .key(key)) })
    }
    func decode(_ type: UInt16.Type, forKey key: Key) throws -> UInt16 {
        try JSONNativeDecoder.integer(type, at: member(key), tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .key(key)) })
    }
    func decode(_ type: UInt32.Type, forKey key: Key) throws -> UInt32 {
        try JSONNativeDecoder.integer(type, at: member(key), tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .key(key)) })
    }
    func decode<T: Decodable>(_ type: T.Type, forKey key: Key) throws -> T {
        try decoder.childValue(type, at: member(key), key: .key(key))
    }
    // The standard library's defaults look the member up three times.
    func decodeIfPresent(_ type: Bool.Type, forKey key: Key) throws -> Bool? {
        guard let value = try presentValue(key) else { return nil }
        return try JSONNativeDecoder.boolean(at: value, tape: decoder.tape, path: { decoder.path(appending: .key(key)) })
    }
    func decodeIfPresent(_ type: String.Type, forKey key: Key) throws -> String? {
        guard let value = try presentValue(key) else { return nil }
        return try JSONNativeDecoder.string(at: value, tape: decoder.tape, path: { decoder.path(appending: .key(key)) })
    }
    func decodeIfPresent(_ type: Double.Type, forKey key: Key) throws -> Double? {
        guard let value = try presentValue(key) else { return nil }
        return try JSONNativeDecoder.floating(type, at: value, tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .key(key)) })
    }
    func decodeIfPresent(_ type: Float.Type, forKey key: Key) throws -> Float? {
        guard let value = try presentValue(key) else { return nil }
        return try JSONNativeDecoder.floating(type, at: value, tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .key(key)) })
    }
    func decodeIfPresent(_ type: Int.Type, forKey key: Key) throws -> Int? {
        guard let value = try presentValue(key) else { return nil }
        return try JSONNativeDecoder.integer(type, at: value, tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .key(key)) })
    }
    func decodeIfPresent(_ type: Int32.Type, forKey key: Key) throws -> Int32? {
        guard let value = try presentValue(key) else { return nil }
        return try JSONNativeDecoder.integer(type, at: value, tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .key(key)) })
    }
    func decodeIfPresent(_ type: Int64.Type, forKey key: Key) throws -> Int64? {
        guard let value = try presentValue(key) else { return nil }
        return try JSONNativeDecoder.integer(type, at: value, tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .key(key)) })
    }
    func decodeIfPresent(_ type: UInt64.Type, forKey key: Key) throws -> UInt64? {
        guard let value = try presentValue(key) else { return nil }
        return try JSONNativeDecoder.integer(type, at: value, tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .key(key)) })
    }
    func decodeIfPresent(_ type: Int8.Type, forKey key: Key) throws -> Int8? {
        guard let value = try presentValue(key) else { return nil }
        return try JSONNativeDecoder.integer(type, at: value, tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .key(key)) })
    }
    func decodeIfPresent(_ type: Int16.Type, forKey key: Key) throws -> Int16? {
        guard let value = try presentValue(key) else { return nil }
        return try JSONNativeDecoder.integer(type, at: value, tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .key(key)) })
    }
    func decodeIfPresent(_ type: UInt.Type, forKey key: Key) throws -> UInt? {
        guard let value = try presentValue(key) else { return nil }
        return try JSONNativeDecoder.integer(type, at: value, tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .key(key)) })
    }
    func decodeIfPresent(_ type: UInt8.Type, forKey key: Key) throws -> UInt8? {
        guard let value = try presentValue(key) else { return nil }
        return try JSONNativeDecoder.integer(type, at: value, tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .key(key)) })
    }
    func decodeIfPresent(_ type: UInt16.Type, forKey key: Key) throws -> UInt16? {
        guard let value = try presentValue(key) else { return nil }
        return try JSONNativeDecoder.integer(type, at: value, tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .key(key)) })
    }
    func decodeIfPresent(_ type: UInt32.Type, forKey key: Key) throws -> UInt32? {
        guard let value = try presentValue(key) else { return nil }
        return try JSONNativeDecoder.integer(type, at: value, tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .key(key)) })
    }
    func decodeIfPresent<T: Decodable>(_ type: T.Type, forKey key: Key) throws -> T? {
        guard let value = try presentValue(key) else { return nil }
        return try decoder.childValue(type, at: value, key: .key(key))
    }
    func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type, forKey key: Key) throws -> KeyedDecodingContainer<NestedKey> { try child(key).container(keyedBy: type) }
    func nestedUnkeyedContainer(forKey key: Key) throws -> any UnkeyedDecodingContainer { try child(key).unkeyedContainer() }
    func superDecoder() throws -> any Decoder { try child(JSONCodingKey("super")) }
    func superDecoder(forKey key: Key) throws -> any Decoder { try child(key) }
}
struct JSONUnkeyedDecodingContainer: UnkeyedDecodingContainer {
    let decoder: JSONNativeDecoder
    var codingPath: [any CodingKey] { decoder.codingPath }
    let count: Int?
    var currentIndex: Int = 0
    /// The entry of the element at `currentIndex`.
    private var cursor: Int
    /// The last element's decoder, reused for the next one unless something kept it.
    private var spare: JSONNativeDecoder?
    init(decoder: JSONNativeDecoder) {
        self.decoder = decoder; count = decoder.tape.count(decoder.node); cursor = decoder.node + 1
    }
    var isAtEnd: Bool { currentIndex == count }
    /// The current element, after the checks a child decoder makes.
    private func element() throws -> Int {
        try decoder.state.check()
        guard !isAtEnd else { throw DecodingError.valueNotFound(JSON.self, .init(codingPath: codingPath, debugDescription: "Unkeyed container exhausted")) }
        try decoder.admitChild(checked: true)
        return cursor
    }
    private mutating func advance() { cursor = decoder.tape.end(cursor); currentIndex += 1 }
    private func child() throws -> JSONNativeDecoder {
        try decoder.child(element(), key: .index(currentIndex))
    }
    mutating func decodeNil() throws -> Bool {
        let nilValue = try decoder.tape.kind(element()) == .null
        if nilValue { advance() }; return nilValue
    }
    mutating func decode(_ type: Bool.Type) throws -> Bool {
        let value = try element(), index = currentIndex
        let result = try JSONNativeDecoder.boolean(at: value, tape: decoder.tape, path: { decoder.path(appending: .index(index)) })
        advance(); return result
    }
    mutating func decode(_ type: String.Type) throws -> String {
        let value = try element(), index = currentIndex
        let result = try JSONNativeDecoder.string(at: value, tape: decoder.tape, path: { decoder.path(appending: .index(index)) })
        advance(); return result
    }
    mutating func decode(_ type: Double.Type) throws -> Double {
        let value = try element(), index = currentIndex
        let result = try JSONNativeDecoder.floating(type, at: value, tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .index(index)) })
        advance(); return result
    }
    mutating func decode(_ type: Float.Type) throws -> Float {
        let value = try element(), index = currentIndex
        let result = try JSONNativeDecoder.floating(type, at: value, tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .index(index)) })
        advance(); return result
    }
    mutating func decode(_ type: Int.Type) throws -> Int {
        let value = try element(), index = currentIndex
        let result = try JSONNativeDecoder.integer(type, at: value, tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .index(index)) })
        advance(); return result
    }
    mutating func decode(_ type: Int32.Type) throws -> Int32 {
        let value = try element(), index = currentIndex
        let result = try JSONNativeDecoder.integer(type, at: value, tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .index(index)) })
        advance(); return result
    }
    mutating func decode(_ type: Int64.Type) throws -> Int64 {
        let value = try element(), index = currentIndex
        let result = try JSONNativeDecoder.integer(type, at: value, tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .index(index)) })
        advance(); return result
    }
    mutating func decode(_ type: UInt64.Type) throws -> UInt64 {
        let value = try element(), index = currentIndex
        let result = try JSONNativeDecoder.integer(type, at: value, tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .index(index)) })
        advance(); return result
    }
    mutating func decode(_ type: Int8.Type) throws -> Int8 {
        let value = try element(), index = currentIndex
        let result = try JSONNativeDecoder.integer(type, at: value, tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .index(index)) })
        advance(); return result
    }
    mutating func decode(_ type: Int16.Type) throws -> Int16 {
        let value = try element(), index = currentIndex
        let result = try JSONNativeDecoder.integer(type, at: value, tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .index(index)) })
        advance(); return result
    }
    mutating func decode(_ type: UInt.Type) throws -> UInt {
        let value = try element(), index = currentIndex
        let result = try JSONNativeDecoder.integer(type, at: value, tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .index(index)) })
        advance(); return result
    }
    mutating func decode(_ type: UInt8.Type) throws -> UInt8 {
        let value = try element(), index = currentIndex
        let result = try JSONNativeDecoder.integer(type, at: value, tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .index(index)) })
        advance(); return result
    }
    mutating func decode(_ type: UInt16.Type) throws -> UInt16 {
        let value = try element(), index = currentIndex
        let result = try JSONNativeDecoder.integer(type, at: value, tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .index(index)) })
        advance(); return result
    }
    mutating func decode(_ type: UInt32.Type) throws -> UInt32 {
        let value = try element(), index = currentIndex
        let result = try JSONNativeDecoder.integer(type, at: value, tape: decoder.tape, state: decoder.state, path: { decoder.path(appending: .index(index)) })
        advance(); return result
    }
    mutating func decode<T: Decodable>(_ type: T.Type) throws -> T {
        let value = try element(), index = currentIndex
        let result = try decoder.childValue(type, at: value, key: .index(index), spare: &spare)
        advance(); return result
    }
    mutating func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type) throws -> KeyedDecodingContainer<NestedKey> { let value = try child().container(keyedBy: type); advance(); return value }
    mutating func nestedUnkeyedContainer() throws -> any UnkeyedDecodingContainer { let value = try child().unkeyedContainer(); advance(); return value }
    mutating func superDecoder() throws -> any Decoder { let value = try child(); advance(); return value }
}
struct JSONSingleDecodingContainer: SingleValueDecodingContainer {
    let decoder: JSONNativeDecoder
    var codingPath: [any CodingKey] { decoder.codingPath }
    func decodeNil() -> Bool { decoder.tape.kind(decoder.node) == .null }
    func decode<T: Decodable>(_ type: T.Type) throws -> T { try decoder.decode(type) }
    func decode(_ type: Bool.Type) throws -> Bool {
        switch decoder.tape.kind(decoder.node) { case .true: return true; case .false: return false; default: throw decoder.mismatch(type) }
    }
    func decode(_ type: String.Type) throws -> String { guard decoder.tape.isString(decoder.node) else { throw decoder.mismatch(type) }; return decoder.tape.string(decoder.node) }
    func decode(_ type: Double.Type) throws -> Double { try decoder.floating(type) }
    func decode(_ type: Float.Type) throws -> Float { try decoder.floating(type) }
    func decode(_ type: Int.Type) throws -> Int { try decoder.integer(type) }
    func decode(_ type: Int8.Type) throws -> Int8 { try decoder.integer(type) }
    func decode(_ type: Int16.Type) throws -> Int16 { try decoder.integer(type) }
    func decode(_ type: Int32.Type) throws -> Int32 { try decoder.integer(type) }
    func decode(_ type: Int64.Type) throws -> Int64 { try decoder.integer(type) }
    func decode(_ type: UInt.Type) throws -> UInt { try decoder.integer(type) }
    func decode(_ type: UInt8.Type) throws -> UInt8 { try decoder.integer(type) }
    func decode(_ type: UInt16.Type) throws -> UInt16 { try decoder.integer(type) }
    func decode(_ type: UInt32.Type) throws -> UInt32 { try decoder.integer(type) }
    func decode(_ type: UInt64.Type) throws -> UInt64 { try decoder.integer(type) }
}
