// SPDX-License-Identifier: Apache-2.0
/// A string token: its byte range between the quotes, and the decoded bytes when
/// the token had escapes. Without escapes the range itself is the decoded text.
package struct JSONBufferText {
    package let range: Range<Int>
    package let decoded: [UInt8]?
    package func string(in bytes: [UInt8]) -> String {
        if let decoded { return String(decoding: decoded, as: UTF8.self) }
        return String(decoding: bytes[range], as: UTF8.self)
    }
}

enum JSONBufferHeadroom {
    @inline(__always)
    static func of(_ meter: borrowing JSONWorkMeter, _ metric: JSONResourceMetric) -> UInt64 {
        let limit = meter.ceiling(metric), used = meter.used(metric)
        return limit > used ? limit - used : 0
    }
}

/// Receives the tokens of a complete buffer after `JSONBufferParser` has checked the
/// grammar and charged every grammar-owned ceiling (nodes, depth, frames, slots).
/// A sink charges only what its own representation adds: key text and the exact-key
/// index of each object.
package protocol JSONBufferSink {
    associatedtype Output
    /// The byte range of the token behind the next call. Only a sink that maps values to
    /// their source needs it; the default does nothing.
    mutating func token(_ range: Range<Int>)
    /// A key of the innermost object; false when the object already holds an exactly equal key.
    mutating func key(_ text: JSONBufferText, in bytes: [UInt8], meter: inout JSONWorkMeter) throws -> Bool
    mutating func open(object: Bool, meter: inout JSONWorkMeter) throws
    mutating func close(object: Bool, meter: inout JSONWorkMeter) throws
    mutating func string(_ text: JSONBufferText, in bytes: [UInt8], meter: inout JSONWorkMeter) throws
    mutating func number(_ storage: JSONNumber.Storage, range: Range<Int>, in bytes: [UInt8], meter: inout JSONWorkMeter) throws
    mutating func boolean(_ value: Bool, meter: inout JSONWorkMeter) throws
    mutating func null(meter: inout JSONWorkMeter) throws
    /// The finished root; called once after the grammar accepted the whole input.
    mutating func finish(_ bytes: [UInt8]) -> Output
}

extension JSONBufferSink {
    @inline(__always) package mutating func token(_ range: Range<Int>) {}
}

/// Builds `JSON` values. Each object's exact-key index serves duplicate detection
/// and then moves into the finished object.
package struct JSONValueSink: JSONBufferSink {
    private struct Frame {
        var keys = JSONExactKeyIndex()
        var key: JSONKey?
        var members: [JSONMember] = []
        var values: [JSON] = []
    }
    private var frames: [Frame] = []
    private var result: JSON = .null
    /// The key whose value comes next in the innermost object.
    package var pendingKey: JSONKey? { frames.last?.key }
    package init() {}

    private mutating func add(_ value: JSON) {
        guard !frames.isEmpty else { result = value; return }
        let last = frames.count - 1
        if let key = frames[last].key {
            frames[last].members.append(JSONMember(key, value: value)); frames[last].key = nil
        } else {
            frames[last].values.append(value)
        }
    }
    package mutating func key(_ text: JSONBufferText, in bytes: [UInt8], meter: inout JSONWorkMeter) throws -> Bool {
        let last = frames.count - 1
        let key = try JSONKey(text.string(in: bytes), meter: &meter)
        guard try frames[last].keys.insert(key, position: frames[last].members.count, meter: &meter) else { return false }
        frames[last].key = key
        return true
    }
    package mutating func open(object: Bool, meter: inout JSONWorkMeter) throws { frames.append(Frame()) }
    package mutating func close(object: Bool, meter: inout JSONWorkMeter) throws {
        let frame = frames.removeLast()
        // The key index moves into the object, which owns its retained slots.
        add(object ? .object(JSONObject(admitted: frame.members, index: frame.keys)) : .array(frame.values))
    }
    package mutating func string(_ text: JSONBufferText, in bytes: [UInt8], meter: inout JSONWorkMeter) throws {
        add(.string(text.string(in: bytes)))
    }
    package mutating func number(_ storage: JSONNumber.Storage, range: Range<Int>, in bytes: [UInt8], meter: inout JSONWorkMeter) throws {
        add(.number(JSONNumber(storage: storage, lexeme: String(decoding: bytes[range], as: UTF8.self))))
    }
    package mutating func boolean(_ value: Bool, meter: inout JSONWorkMeter) throws { add(.boolean(value)) }
    package mutating func null(meter: inout JSONWorkMeter) throws { add(.null) }
    package mutating func finish(_ bytes: [UInt8]) -> JSON { result }
}

/// Builds `JSON` values together with the source span of every value and member key.
package struct JSONMappedValueSink: JSONBufferSink {
    private var values = JSONValueSink()
    private var map = JSONSourceMapBuilder()
    private var range = 0..<0
    package init() {}

    package mutating func token(_ range: Range<Int>) { self.range = range }
    package mutating func key(_ text: JSONBufferText, in bytes: [UInt8], meter: inout JSONWorkMeter) throws -> Bool {
        guard try values.key(text, in: bytes, meter: &meter) else { return false }
        if let key = values.pendingKey { try map.key(key, at: range, meter: &meter) }
        return true
    }
    package mutating func open(object: Bool, meter: inout JSONWorkMeter) throws {
        try map.open(at: range, meter: &meter); try values.open(object: object, meter: &meter)
    }
    package mutating func close(object: Bool, meter: inout JSONWorkMeter) throws {
        try map.close(at: range, meter: &meter); try values.close(object: object, meter: &meter)
    }
    package mutating func string(_ text: JSONBufferText, in bytes: [UInt8], meter: inout JSONWorkMeter) throws {
        try map.scalar(at: range, meter: &meter); try values.string(text, in: bytes, meter: &meter)
    }
    package mutating func number(_ storage: JSONNumber.Storage, range: Range<Int>, in bytes: [UInt8], meter: inout JSONWorkMeter) throws {
        try map.scalar(at: range, meter: &meter); try values.number(storage, range: range, in: bytes, meter: &meter)
    }
    package mutating func boolean(_ value: Bool, meter: inout JSONWorkMeter) throws {
        try map.scalar(at: range, meter: &meter); try values.boolean(value, meter: &meter)
    }
    package mutating func null(meter: inout JSONWorkMeter) throws {
        try map.scalar(at: range, meter: &meter); try values.null(meter: &meter)
    }
    package mutating func finish(_ bytes: [UInt8]) -> (root: JSON, map: JSONSourceMap) { (values.finish(bytes), map.finish()) }
}
