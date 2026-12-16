// SPDX-License-Identifier: Apache-2.0
/// Writes a whole value into one byte buffer: the same bytes as `JSONWritingCursor`
/// for every `JSONWritingOptions`, without its one-step-per-byte pull loop.
///
/// Strings without bytes to escape are copied as one run; numbers, punctuation and
/// indentation are appended directly. Output is charged per flushed run instead of
/// per byte. A run that would pass the `outputBytes` or `retainedBytes` ceiling is
/// charged up to the smaller headroom and then one byte at a time, so it fails at the
/// same byte with the same attempted usage as the cursor. Work units are charged per
/// value and run, so reported `workUnits` are lower.
package struct JSONBufferWriter: ~Copyable {
    private let options: JSONWritingOptions
    private var bytes: [UInt8] = []
    private var charged = 0
    private static let flushThreshold = 1 << 14

    package init(options: JSONWritingOptions) { self.options = options }

    package consuming func write(_ value: JSON, meter: inout JSONWorkMeter) throws -> [UInt8] {
        try meter.retain(JSONLogicalWeights.frame)
        try writeValue(.json(value), meter: &meter)
        try flush(meter: &meter)
        try meter.release(JSONLogicalWeights.frame)
        return bytes
    }
    /// Writes a Codable encoder's tree as the `JSON` it would materialize into.
    package consuming func write(encoded box: JSONEncodingBox, meter: inout JSONWorkMeter) throws -> [UInt8] {
        try meter.retain(JSONLogicalWeights.frame)
        try writeValue(.slot(.box(box)), meter: &meter)
        try flush(meter: &meter)
        try meter.release(JSONLogicalWeights.frame)
        return bytes
    }

    // MARK: Output accounting

    private mutating func flushIfNeeded(meter: inout JSONWorkMeter) throws {
        if bytes.count - charged >= Self.flushThreshold { try flush(meter: &meter) }
    }
    /// Charges `charge(.outputBytes)` then `retain(1)` for each uncharged byte, as the cursor does.
    private mutating func flush(meter: inout JSONWorkMeter) throws {
        let pending = UInt64(bytes.count - charged)
        guard pending > 0 else { return }
        let fits = min(Self.headroom(meter, .outputBytes), Self.headroom(meter, .retainedBytes))
        if pending <= fits {
            try meter.charge(.outputBytes, pending); try meter.retain(pending)
        } else {
            if fits > 0 { try meter.charge(.outputBytes, fits); try meter.retain(fits) }
            for _ in fits..<pending { try meter.charge(.outputBytes); try meter.retain(1) }
        }
        charged = bytes.count
    }
    private static func headroom(_ meter: borrowing JSONWorkMeter, _ metric: JSONResourceMetric) -> UInt64 {
        let limit = meter.limits[metric], used = meter.used(metric)
        return limit > used ? limit - used : 0
    }

    // MARK: Values

    private enum Frame {
        case array([JSON], next: Int, depth: Int)
        case object([JSONMember], next: Int, depth: Int)
        case slots([JSONEncodingSlot], next: Int, depth: Int)
        case members([(JSONKey, JSONEncodingSlot)], next: Int, depth: Int)
    }
    private enum Item {
        case json(JSON)
        case slot(JSONEncodingSlot)
    }

    private mutating func newline(_ depth: Int) throws {
        guard let indentation = options.indentation else { return }
        let (units, overflow) = depth.multipliedReportingOverflow(by: indentation)
        guard !overflow else { throw JSONFailure(.configuration, code: .invalidLimits) }
        bytes.append(10)
        if units > 0 { bytes.append(contentsOf: repeatElement(options.indentationUnit == .spaces ? 32 : 9, count: units)) }
    }

    private mutating func writeValue(_ root: Item, meter: inout JSONWorkMeter) throws {
        var stack: [Frame] = []
        var pending: Item? = root, depth = 0
        while true {
            if let item = pending {
                pending = nil
                try meter.work()
                let value: JSON
                switch item {
                case .json(let json), .slot(.value(let json)): value = json
                case .slot(.box(let box)):
                    switch box.storage {
                    case .unset: throw EncodingError.invalidValue("unset", .init(codingPath: [], debugDescription: "No value was encoded"))
                    case .value(let json): value = json
                    case .unkeyed(let storage):
                        bytes.append(91)
                        if storage.slots.isEmpty { bytes.append(93) }
                        else {
                            try meter.retain(JSONLogicalWeights.frame)
                            stack.append(.slots(storage.slots, next: 0, depth: depth))
                        }
                        try flushIfNeeded(meter: &meter)
                        continue
                    case .keyed(let storage):
                        bytes.append(123)
                        if storage.members.isEmpty { bytes.append(125) }
                        else {
                            let members = try ordered(storage.members, meter: &meter)
                            try meter.retain(JSONLogicalWeights.frame)
                            stack.append(.members(members, next: 0, depth: depth))
                        }
                        try flushIfNeeded(meter: &meter)
                        continue
                    }
                }
                switch value {
                case .null: bytes.append(contentsOf: [110, 117, 108, 108])
                case .boolean(true): bytes.append(contentsOf: [116, 114, 117, 101])
                case .boolean(false): bytes.append(contentsOf: [102, 97, 108, 115, 101])
                case .string(let text): try quoted(text, meter: &meter)
                case .number(let number): try self.number(number, meter: &meter)
                case .array(let values):
                    bytes.append(91)
                    if values.isEmpty { bytes.append(93) }
                    else {
                        try meter.retain(JSONLogicalWeights.frame)
                        stack.append(.array(values, next: 0, depth: depth))
                    }
                case .object(let object):
                    bytes.append(123)
                    if object.isEmpty { bytes.append(125) }
                    else {
                        let members = try ordered(object, meter: &meter)
                        try meter.retain(JSONLogicalWeights.frame)
                        stack.append(.object(members, next: 0, depth: depth))
                    }
                }
                try flushIfNeeded(meter: &meter)
            }
            guard let top = stack.popLast() else { return }
            switch top {
            case .array(let values, let next, let level):
                if next == values.count {
                    try newline(level); bytes.append(93)
                    try meter.release(JSONLogicalWeights.frame)
                    continue
                }
                if next > 0 { bytes.append(44) }
                try newline(level + 1)
                stack.append(.array(values, next: next + 1, depth: level))
                pending = .json(values[next]); depth = level + 1
            case .object(let members, let next, let level):
                if next == members.count {
                    try newline(level); bytes.append(125)
                    try meter.release(JSONLogicalWeights.frame)
                    continue
                }
                if next > 0 { bytes.append(44) }
                try newline(level + 1)
                try quoted(members[next].key.string, meter: &meter)
                bytes.append(58)
                if options.indentation != nil { bytes.append(32) }
                stack.append(.object(members, next: next + 1, depth: level))
                pending = .json(members[next].value); depth = level + 1
            case .slots(let slots, let next, let level):
                if next == slots.count {
                    try newline(level); bytes.append(93)
                    try meter.release(JSONLogicalWeights.frame)
                    continue
                }
                if next > 0 { bytes.append(44) }
                try newline(level + 1)
                stack.append(.slots(slots, next: next + 1, depth: level))
                pending = .slot(slots[next]); depth = level + 1
            case .members(let members, let next, let level):
                if next == members.count {
                    try newline(level); bytes.append(125)
                    try meter.release(JSONLogicalWeights.frame)
                    continue
                }
                if next > 0 { bytes.append(44) }
                try newline(level + 1)
                try quoted(members[next].0.string, meter: &meter)
                bytes.append(58)
                if options.indentation != nil { bytes.append(32) }
                stack.append(.members(members, next: next + 1, depth: level))
                pending = .slot(members[next].1); depth = level + 1
            }
        }
    }

    /// Keys sort by unsigned UTF-8 byte order, which is Unicode scalar order. Keys in
    /// one object are distinct, so the order is total and stability does not matter.
    private func ordered(_ object: JSONObject, meter: inout JSONWorkMeter) throws -> [JSONMember] {
        guard options.keyOrder == .scalar else { return object.members }
        let count = UInt64(object.count)
        try meter.retain(count * JSONLogicalWeights.member)
        // A comparison sort makes about n log2 n comparisons.
        try meter.work(count * UInt64(max(1, UInt64.bitWidth - count.leadingZeroBitCount)))
        let sorted = object.members.sorted { $0.key.string.utf8.lexicographicallyPrecedes($1.key.string.utf8) }
        try meter.release(count * JSONLogicalWeights.member)
        return sorted
    }

    private func ordered(_ members: [(JSONKey, JSONEncodingSlot)], meter: inout JSONWorkMeter) throws -> [(JSONKey, JSONEncodingSlot)] {
        guard options.keyOrder == .scalar else { return members }
        let count = UInt64(members.count)
        try meter.retain(count * JSONLogicalWeights.member)
        try meter.work(count * UInt64(max(1, UInt64.bitWidth - count.leadingZeroBitCount)))
        let sorted = members.sorted { $0.0.string.utf8.lexicographicallyPrecedes($1.0.string.utf8) }
        try meter.release(count * JSONLogicalWeights.member)
        return sorted
    }

    private mutating func quoted(_ text: String, meter: inout JSONWorkMeter) throws {
        let utf8 = text.utf8
        try meter.work(UInt64(utf8.count))
        bytes.append(34)
        var clean = true
        for byte in utf8 where byte < 32 || byte == 34 || byte == 92 { clean = false; break }
        if clean { bytes.append(contentsOf: utf8) }
        else {
            for byte in utf8 {
                switch byte {
                case 34, 92: bytes.append(92); bytes.append(byte)
                case 0...31:
                    bytes.append(contentsOf: [92, 117, 48, 48, Self.hex[Int(byte >> 4)], Self.hex[Int(byte & 15)]])
                default: bytes.append(byte)
                }
            }
        }
        bytes.append(34)
        try flushIfNeeded(meter: &meter)
    }
    private static let hex: [UInt8] = Array("0123456789abcdef".utf8)

    private mutating func number(_ number: JSONNumber, meter: inout JSONWorkMeter) throws {
        if options.numberStyle == .preserved, let lexeme = number.originalLexeme {
            try meter.work(UInt64(lexeme.utf8.count)); bytes.append(contentsOf: lexeme.utf8); return
        }
        let negative: Bool, digitCount: Int, exponent: Int64
        if let s = number.small {
            negative = s.negative; exponent = s.exponent
            if negative { bytes.append(45) }
            let start = bytes.count
            s.appendDigits(to: &bytes)
            digitCount = bytes.count - start
            try meter.work(UInt64(digitCount))
        } else {
            let c = number.components
            negative = c.negative; digitCount = c.digits.count; exponent = c.exponent
            try meter.work(UInt64(digitCount))
            if negative { bytes.append(45) }
            for digit in c.digits { bytes.append(digit &+ 48) }
        }
        // Same expansion bound as the cursor: at most 21 decimal digits in all.
        if options.numberStyle == .preserved, options.writesPlainConstructedIntegers,
           number.originalLexeme == nil, exponent > 0,
           digitCount <= 21, exponent <= Int64(21 - digitCount) {
            try meter.work(UInt64(exponent))
            bytes.append(contentsOf: repeatElement(48, count: Int(exponent)))
        } else if exponent != 0 {
            bytes.append(101); appendInteger(exponent)
        }
    }
    /// Appends a decimal integer without building a String.
    private mutating func appendInteger(_ value: Int64) {
        if value < 0 { bytes.append(45) }
        SmallDecimal(negative: false, coefficient: value.magnitude, exponent: 0).appendDigits(to: &bytes)
    }
}
