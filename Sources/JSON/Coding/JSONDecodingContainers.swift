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
        try meter.work(UInt64(key.text.utf8.count))
        var slot = Int(key.hash) & mask
        while slots[slot] != 0 {
            let candidate = slots[slot] - 1
            try meter.work()
            if tape.matches(candidate, key) { return candidate }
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
        let tape = decoder.tape, key = JSONTapeKey(text)
        // Models usually read members in document order: try the member after the last
        // one found first, then scan on from it and wrap around to the members before it.
        let first = decoder.node + 1, end = tape.end(decoder.node)
        let resume = decoder.memberHint > first && decoder.memberHint < end ? decoder.memberHint : first
        if resume < end {
            try decoder.state.meter.work()
            if tape.matches(resume, key) { decoder.memberHint = tape.end(resume + 1); return resume + 1 }
        }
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
                if tape.matches(child, key) { decoder.memberHint = next; return child + 1 }
                child = next
            }
            guard stop == end, resume > first else { return nil }
            child = first; stop = resume
        }
    }
    /// The value entry for `key` under the key strategy. A miss under a converting
    /// strategy also checks each member's converted name, so every key `allKeys`
    /// lists is found even where the two conversions are not inverse (`a__b`).
    private func lookup(_ key: any CodingKey) throws -> Int? {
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
    /// The member value for `key`, after the checks a child decoder makes.
    private func member(_ key: any CodingKey) throws -> Int {
        try decoder.state.check()
        guard let value = try lookup(key) else {
            throw DecodingError.keyNotFound(key, .init(codingPath: codingPath, debugDescription: "Required JSON member absent"))
        }
        try decoder.admitChild(checked: true)
        return value
    }
    private func child(_ key: any CodingKey) throws -> JSONNativeDecoder {
        try decoder.child(member(key), key: .key(key), admitted: true)
    }
    private func path(_ key: any CodingKey) -> () -> [any CodingKey] { { decoder.path(appending: .key(key)) } }
    func decodeNil(forKey key: Key) throws -> Bool { try decoder.tape.kind(member(key)) == .null }
    func decode(_ type: Bool.Type, forKey key: Key) throws -> Bool { try scalar(type, key) }
    func decode(_ type: String.Type, forKey key: Key) throws -> String { try scalar(type, key) }
    func decode(_ type: Double.Type, forKey key: Key) throws -> Double { try scalar(type, key) }
    func decode(_ type: Float.Type, forKey key: Key) throws -> Float { try scalar(type, key) }
    func decode(_ type: Int.Type, forKey key: Key) throws -> Int { try scalar(type, key) }
    func decode(_ type: Int32.Type, forKey key: Key) throws -> Int32 { try scalar(type, key) }
    func decode(_ type: Int64.Type, forKey key: Key) throws -> Int64 { try scalar(type, key) }
    func decode(_ type: UInt64.Type, forKey key: Key) throws -> UInt64 { try scalar(type, key) }
    func decode(_ type: Int8.Type, forKey key: Key) throws -> Int8 { try scalar(type, key) }
    func decode(_ type: Int16.Type, forKey key: Key) throws -> Int16 { try scalar(type, key) }
    func decode(_ type: UInt.Type, forKey key: Key) throws -> UInt { try scalar(type, key) }
    func decode(_ type: UInt8.Type, forKey key: Key) throws -> UInt8 { try scalar(type, key) }
    func decode(_ type: UInt16.Type, forKey key: Key) throws -> UInt16 { try scalar(type, key) }
    func decode(_ type: UInt32.Type, forKey key: Key) throws -> UInt32 { try scalar(type, key) }
    private func scalar<T: Decodable>(_ type: T.Type, _ key: Key) throws -> T {
        let value = try member(key)
        guard let result = try JSONNativeDecoder.scalar(type, at: value, tape: decoder.tape, state: decoder.state, path: path(key)) else {
            return try decoder.child(value, key: .key(key), admitted: true).decode(type, checked: true)
        }
        return result
    }
    func decode<T: Decodable>(_ type: T.Type, forKey key: Key) throws -> T {
        let value = try member(key)
        if let result = try JSONNativeDecoder.scalar(type, at: value, tape: decoder.tape, state: decoder.state, path: path(key)) { return result }
        return try decoder.child(value, key: .key(key), admitted: true).decode(type, checked: true)
    }
    func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type, forKey key: Key) throws -> KeyedDecodingContainer<NestedKey> { try child(key).container(keyedBy: type) }
    func nestedUnkeyedContainer(forKey key: Key) throws -> any UnkeyedDecodingContainer { try child(key).unkeyedContainer() }
    func superDecoder() throws -> any Decoder { try child(JSONCodingKey("super") as any CodingKey) }
    func superDecoder(forKey key: Key) throws -> any Decoder { try child(key) }
}
struct JSONUnkeyedDecodingContainer: UnkeyedDecodingContainer {
    let decoder: JSONNativeDecoder
    var codingPath: [any CodingKey] { decoder.codingPath }
    let count: Int?
    var currentIndex: Int = 0
    /// The entry of the element at `currentIndex`.
    private var cursor: Int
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
        try decoder.child(element(), key: .index(currentIndex), admitted: true)
    }
    private var path: () -> [any CodingKey] { { [decoder, currentIndex] in decoder.path(appending: .index(currentIndex)) } }
    mutating func decodeNil() throws -> Bool {
        let nilValue = try decoder.tape.kind(element()) == .null
        if nilValue { advance() }; return nilValue
    }
    mutating func decode(_ type: Bool.Type) throws -> Bool { try scalar(type) }
    mutating func decode(_ type: String.Type) throws -> String { try scalar(type) }
    mutating func decode(_ type: Double.Type) throws -> Double { try scalar(type) }
    mutating func decode(_ type: Float.Type) throws -> Float { try scalar(type) }
    mutating func decode(_ type: Int.Type) throws -> Int { try scalar(type) }
    mutating func decode(_ type: Int32.Type) throws -> Int32 { try scalar(type) }
    mutating func decode(_ type: Int64.Type) throws -> Int64 { try scalar(type) }
    mutating func decode(_ type: UInt64.Type) throws -> UInt64 { try scalar(type) }
    mutating func decode(_ type: Int8.Type) throws -> Int8 { try scalar(type) }
    mutating func decode(_ type: Int16.Type) throws -> Int16 { try scalar(type) }
    mutating func decode(_ type: UInt.Type) throws -> UInt { try scalar(type) }
    mutating func decode(_ type: UInt8.Type) throws -> UInt8 { try scalar(type) }
    mutating func decode(_ type: UInt16.Type) throws -> UInt16 { try scalar(type) }
    mutating func decode(_ type: UInt32.Type) throws -> UInt32 { try scalar(type) }
    private mutating func scalar<T: Decodable>(_ type: T.Type) throws -> T {
        let value = try element()
        let result = try JSONNativeDecoder.scalar(type, at: value, tape: decoder.tape, state: decoder.state, path: path)
            ?? decoder.child(value, key: .index(currentIndex), admitted: true).decode(type, checked: true)
        advance(); return result
    }
    mutating func decode<T: Decodable>(_ type: T.Type) throws -> T {
        let value = try element()
        if let result = try JSONNativeDecoder.scalar(type, at: value, tape: decoder.tape, state: decoder.state, path: path) { advance(); return result }
        let result = try decoder.child(value, key: .index(currentIndex), admitted: true).decode(type, checked: true); advance(); return result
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
