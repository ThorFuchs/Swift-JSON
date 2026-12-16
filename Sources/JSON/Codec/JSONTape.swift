// SPDX-License-Identifier: Apache-2.0
/// A parsed document as one flat array of entries in document order, for Codable
/// decoding without building `JSON` values.
///
/// A container entry stores its element count and the index just past its last
/// descendant, so a decoder skips a subtree in one step. Object members are a key
/// entry followed by the value's entries. Strings without escapes stay byte ranges
/// of the input and become `String`s only when a model asks for them; numbers with
/// at most 19 significant digits stay inline decimals.
///
/// Keys compare by their exact decoded UTF-8 bytes, which is Unicode scalar identity.
package final class JSONTape: Sendable {
    package enum Kind: UInt8, Sendable {
        case null, `true`, `false`
        /// `offset`: first byte after the opening quote; `side`: byte length.
        case rawString
        /// `side`: index into `strings`.
        case string
        /// `offset`/`length`: the token; `side`: index into `smalls`.
        case small
        /// `side`: index into `numbers`.
        case number
        /// `offset`: index past the last descendant; `side`: element or member count.
        case array, object
    }
    package struct Entry: Sendable {
        package var kind: Kind
        package var length: UInt32
        package var offset: Int
        package var side: Int
    }
    package let bytes: [UInt8]
    package let entries: [Entry]
    package let smalls: [SmallDecimal]
    package let numbers: [JSONNumber]
    package let strings: [String]

    package init(bytes: [UInt8], entries: [Entry], smalls: [SmallDecimal], numbers: [JSONNumber], strings: [String]) {
        self.bytes = bytes; self.entries = entries; self.smalls = smalls; self.numbers = numbers; self.strings = strings
    }

    /// A tape over an existing value, for decoders that start from `JSON`.
    package convenience init(value: JSON) {
        var entries: [Entry] = [], numbers: [JSONNumber] = [], strings: [String] = []
        func string(_ text: String) {
            entries.append(Entry(kind: .string, length: 0, offset: 0, side: strings.count)); strings.append(text)
        }
        func add(_ value: JSON) {
            switch value {
            case .null: entries.append(Entry(kind: .null, length: 0, offset: 0, side: 0))
            case .boolean(let flag): entries.append(Entry(kind: flag ? .true : .false, length: 0, offset: 0, side: 0))
            case .string(let text): string(text)
            case .number(let number):
                entries.append(Entry(kind: .number, length: 0, offset: 0, side: numbers.count)); numbers.append(number)
            case .array(let values):
                let at = entries.count
                entries.append(Entry(kind: .array, length: 0, offset: 0, side: values.count))
                for element in values { add(element) }
                entries[at].offset = entries.count
            case .object(let object):
                let at = entries.count
                entries.append(Entry(kind: .object, length: 0, offset: 0, side: object.count))
                for member in object { string(member.key.string); add(member.value) }
                entries[at].offset = entries.count
            }
        }
        add(value)
        self.init(bytes: [], entries: entries, smalls: [], numbers: numbers, strings: strings)
    }

    @inline(__always) package func kind(_ index: Int) -> Kind { entries[index].kind }
    /// The index just past the subtree that starts at `index`.
    @inline(__always) package func end(_ index: Int) -> Int {
        let entry = entries[index]
        return entry.kind == .array || entry.kind == .object ? entry.offset : index + 1
    }
    @inline(__always) package func count(_ index: Int) -> Int { entries[index].side }
    package func isString(_ index: Int) -> Bool { let kind = entries[index].kind; return kind == .rawString || kind == .string }
    package func isNumber(_ index: Int) -> Bool { let kind = entries[index].kind; return kind == .small || kind == .number }
    /// The decoded text of a string entry.
    package func string(_ index: Int) -> String {
        let entry = entries[index]
        if entry.kind == .string { return strings[entry.side] }
        return String(decoding: bytes[entry.offset..<(entry.offset + entry.side)], as: UTF8.self)
    }
    /// The inline decimal of a short number entry.
    @inline(__always) package func small(_ index: Int) -> SmallDecimal? {
        let entry = entries[index]
        return entry.kind == .small ? smalls[entry.side] : nil
    }
    /// The exact number of a number entry, with its original spelling.
    package func number(_ index: Int) -> JSONNumber {
        let entry = entries[index]
        if entry.kind == .number { return numbers[entry.side] }
        let lexeme = String(decoding: bytes[entry.offset..<(entry.offset + Int(entry.length))], as: UTF8.self)
        return JSONNumber(small: smalls[entry.side], lexeme: lexeme)
    }
    /// Whether the string entry at `index` spells exactly `key` (Unicode scalar identity).
    package func matches(_ index: Int, _ key: String) -> Bool {
        let entry = entries[index]
        if entry.kind == .string { return strings[entry.side].utf8.elementsEqual(key.utf8) }
        return Self.equals(bytes, entry.offset, entry.side, key)
    }
    /// Whether `length` bytes at `offset` spell `key`: lengths first, then a plain byte loop
    /// (cheaper than the generic `elementsEqual` of a slice and a UTF-8 view).
    @inline(__always)
    static func equals(_ bytes: [UInt8], _ offset: Int, _ length: Int, _ key: String) -> Bool {
        let utf8 = key.utf8
        guard utf8.count == length else { return false }
        var position = offset
        for byte in utf8 {
            if bytes[position] != byte { return false }
            position &+= 1
        }
        return true
    }
    /// Whether two equally long byte ranges are equal.
    @inline(__always)
    static func equals(_ bytes: [UInt8], _ a: Int, _ b: Int, length: Int) -> Bool {
        var offset = 0
        while offset < length {
            if bytes[a &+ offset] != bytes[b &+ offset] { return false }
            offset &+= 1
        }
        return true
    }
    /// Whether two string entries spell the same key.
    package func sameKey(_ a: Int, _ b: Int) -> Bool {
        let x = entries[a], y = entries[b]
        switch (x.kind == .string, y.kind == .string) {
        case (false, false):
            guard x.side == y.side else { return false }
            return Self.equals(bytes, x.offset, y.offset, length: x.side)
        case (true, true): return strings[x.side].utf8.elementsEqual(strings[y.side].utf8)
        case (true, false): return matches(a, string(b))
        case (false, true): return matches(b, string(a))
        }
    }
    /// FNV-1a over the decoded key bytes.
    package func keyHash(_ index: Int) -> UInt64 {
        var hash: UInt64 = 14695981039346656037
        let entry = entries[index]
        if entry.kind == .string {
            for byte in strings[entry.side].utf8 { hash = (hash ^ UInt64(byte)) &* 1099511628211 }
        } else {
            for byte in bytes[entry.offset..<(entry.offset + entry.side)] { hash = (hash ^ UInt64(byte)) &* 1099511628211 }
        }
        return hash
    }
    package static func keyHash(_ key: String) -> UInt64 {
        var hash: UInt64 = 14695981039346656037
        for byte in key.utf8 { hash = (hash ^ UInt64(byte)) &* 1099511628211 }
        return hash
    }

    /// Builds the `JSON` value of a subtree. The tape's values were admitted when it
    /// was built; object indexes are rebuilt under `meter`.
    package func value(at index: Int, meter: inout JSONWorkMeter) throws -> JSON {
        let entry = entries[index]
        switch entry.kind {
        case .null: return .null
        case .true: return .boolean(true)
        case .false: return .boolean(false)
        case .rawString, .string: return .string(string(index))
        case .small, .number: return .number(number(index))
        case .array:
            var values: [JSON] = []
            values.reserveCapacity(entry.side)
            var child = index + 1
            while child < entry.offset { try meter.checkpoint(); values.append(try value(at: child, meter: &meter)); child = end(child) }
            return .array(values)
        case .object:
            var members: [JSONMember] = []
            members.reserveCapacity(entry.side)
            var child = index + 1
            while child < entry.offset {
                try meter.checkpoint()
                members.append(JSONMember(JSONKey(string(child)), value: try value(at: child + 1, meter: &meter)))
                child = end(child + 1)
            }
            return .object(try JSONObject.indexed(admitted: members, meter: &meter))
        }
    }
}

/// Retained-bytes footprint of an object's exact-key index: the same growth steps
/// and charges as `JSONExactKeyIndex`, so tape and value parsing fail at the same
/// `retainedBytes` and `objectMembers` ceilings.
struct JSONKeyIndexFootprint {
    private var count = 0
    private var capacity = 0
    private var table = 0
    private var retained: UInt64 { UInt64(capacity) * JSONLogicalWeights.indexSlot }
    private func bytes(_ slots: Int, meter: inout JSONWorkMeter) throws -> UInt64 {
        let (bytes, overflow) = UInt64(slots).multipliedReportingOverflow(by: JSONLogicalWeights.indexSlot)
        guard !overflow else { throw JSONFailure(.resource, code: .counterOverflow) }
        try meter.require(.retainedBytes, bytes)
        return bytes
    }
    mutating func insert(meter: inout JSONWorkMeter) throws {
        try meter.require(.objectMembers, UInt64(count) + 1)
        if count < 31 {
            if count == capacity {
                let next = min(Int(meter.limits[.objectMembers]), max(1, capacity * 2))
                let nextBytes = try bytes(next, meter: &meter)
                try meter.retain(nextBytes)
                do { try meter.work(UInt64(count) + 1) } catch { try meter.release(nextBytes); throw error }
                try meter.release(retained)
                capacity = next
            }
        } else if table == 0 || count >= table / 2 {
            let (next, overflow) = max(32, table).multipliedReportingOverflow(by: 2)
            guard !overflow else { throw JSONFailure(.resource, code: .counterOverflow) }
            let nextBytes = try bytes(next, meter: &meter)
            try meter.retain(nextBytes)
            do { try meter.work(UInt64(next)) } catch { try meter.release(nextBytes); throw error }
            try meter.release(retained)
            table = next; capacity = next
        }
        count += 1
    }
}

/// Writes a `JSONTape`. Duplicate keys are found by comparing the decoded bytes of
/// each new key with the object's earlier keys, through a hash index past 16 keys.
package struct JSONTapeSink: JSONBufferSink {
    private struct Frame {
        var entry: Int
        var keysStart: Int
        var footprint = JSONKeyIndexFootprint()
        var index: [UInt64: [Int]]? = nil
    }
    private var entries: [JSONTape.Entry] = []
    private var smalls: [SmallDecimal] = []
    private var numbers: [JSONNumber] = []
    private var strings: [String] = []
    private var frames: [Frame] = []
    /// Key entries of every open object, innermost last, and their FNV-1a hashes:
    /// duplicate checks compare bytes only when the hashes agree.
    private var keys: [Int] = []
    private var keyHashes: [UInt64] = []
    package init(capacity: Int = 0) { entries.reserveCapacity(capacity) }

    private mutating func text(_ text: JSONBufferText) {
        if let decoded = text.decoded {
            entries.append(.init(kind: .string, length: 0, offset: 0, side: strings.count))
            strings.append(String(decoding: decoded, as: UTF8.self))
        } else {
            entries.append(.init(kind: .rawString, length: 0, offset: text.range.lowerBound, side: text.range.count))
        }
    }
    package mutating func key(_ token: JSONBufferText, in bytes: [UInt8], meter: inout JSONWorkMeter) throws -> Bool {
        let last = frames.count - 1
        try meter.work(UInt64(token.decoded?.count ?? token.range.count))
        text(token)
        let new = entries.count - 1
        let start = frames[last].keysStart, seen = keys.count - start
        let value = hash(new, bytes)
        if frames[last].index == nil {
            for position in start..<keys.count {
                try meter.work()
                if keyHashes[position] == value, same(keys[position], new, bytes) { entries.removeLast(); return false }
            }
            if seen + 1 > 16 {
                var index: [UInt64: [Int]] = [:]
                for position in start..<keys.count { index[keyHashes[position], default: []].append(keys[position]) }
                index[value, default: []].append(new)
                frames[last].index = index
            }
        } else {
            for candidate in frames[last].index![value] ?? [] {
                try meter.work()
                if same(candidate, new, bytes) { entries.removeLast(); return false }
            }
            frames[last].index![value, default: []].append(new)
        }
        do { try frames[last].footprint.insert(meter: &meter) } catch { entries.removeLast(); throw error }
        keys.append(new); keyHashes.append(value)
        return true
    }
    private func same(_ a: Int, _ b: Int, _ bytes: [UInt8]) -> Bool {
        let x = entries[a], y = entries[b]
        switch (x.kind == .string, y.kind == .string) {
        case (false, false):
            guard x.side == y.side else { return false }
            return JSONTape.equals(bytes, x.offset, y.offset, length: x.side)
        case (true, true): return strings[x.side].utf8.elementsEqual(strings[y.side].utf8)
        case (true, false): return JSONTape.equals(bytes, y.offset, y.side, strings[x.side])
        case (false, true): return JSONTape.equals(bytes, x.offset, x.side, strings[y.side])
        }
    }
    private func hash(_ index: Int, _ bytes: [UInt8]) -> UInt64 {
        var hash: UInt64 = 14695981039346656037
        let entry = entries[index]
        if entry.kind == .string {
            for byte in strings[entry.side].utf8 { hash = (hash ^ UInt64(byte)) &* 1099511628211 }
        } else {
            for byte in bytes[entry.offset..<(entry.offset + entry.side)] { hash = (hash ^ UInt64(byte)) &* 1099511628211 }
        }
        return hash
    }
    package mutating func open(object: Bool, meter: inout JSONWorkMeter) throws {
        frames.append(Frame(entry: entries.count, keysStart: keys.count))
        entries.append(.init(kind: object ? .object : .array, length: 0, offset: 0, side: 0))
    }
    package mutating func close(object: Bool, meter: inout JSONWorkMeter) throws {
        let frame = frames.removeLast()
        var count = 0
        if object {
            count = keys.count - frame.keysStart
            keys.removeSubrange(frame.keysStart...); keyHashes.removeSubrange(frame.keysStart...)
        }
        else {
            var child = frame.entry + 1
            while child < entries.count {
                count += 1
                let entry = entries[child]
                child = entry.kind == .array || entry.kind == .object ? entry.offset : child + 1
            }
        }
        entries[frame.entry].offset = entries.count
        entries[frame.entry].side = count
    }
    package mutating func string(_ token: JSONBufferText, in bytes: [UInt8], meter: inout JSONWorkMeter) throws { text(token) }
    package mutating func number(_ storage: JSONNumber.Storage, range: Range<Int>, in bytes: [UInt8], meter: inout JSONWorkMeter) throws {
        if case .small(let small) = storage, let length = UInt32(exactly: range.count) {
            entries.append(.init(kind: .small, length: length, offset: range.lowerBound, side: smalls.count))
            smalls.append(small)
        } else {
            entries.append(.init(kind: .number, length: 0, offset: 0, side: numbers.count))
            numbers.append(JSONNumber(storage: storage, lexeme: String(decoding: bytes[range], as: UTF8.self)))
        }
    }
    package mutating func boolean(_ value: Bool, meter: inout JSONWorkMeter) throws {
        entries.append(.init(kind: value ? .true : .false, length: 0, offset: 0, side: 0))
    }
    package mutating func null(meter: inout JSONWorkMeter) throws { entries.append(.init(kind: .null, length: 0, offset: 0, side: 0)) }
    package mutating func finish(_ bytes: [UInt8]) -> JSONTape {
        JSONTape(bytes: bytes, entries: entries, smalls: smalls, numbers: numbers, strings: strings)
    }
}
