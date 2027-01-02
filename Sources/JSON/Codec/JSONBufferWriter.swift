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
    let options: JSONWritingOptions
    /// The buffer; `JSONStreamWriter` also edits it in place (see `didRemove`).
    var bytes: [UInt8] = []
    // For scratch output, charged also represents the retained high-water
    // reservation. Removing bytes does not relinquish the underlying capacity.
    private var charged = 0
    private let countsOutput: Bool
    private let boundedScratch: Bool
    /// RFC 8785 mode: UTF-16 key order, short escapes and ECMAScript numbers.
    private let canonical: JSONCanonicalWriter.NumberPolicy?
    /// The trees behind the placeholders of a streamed document, while it is finished.
    private var detached: [JSONDetachedEncoding] = []
    private static let flushThreshold = 1 << 14

    /// - Parameter countsOutput: `false` for scratch bytes that a caller transforms
    ///   before output (for example HTML highlighting): they are retained, not charged
    ///   as `outputBytes`.
    package init(options: JSONWritingOptions, countsOutput: Bool = true, boundedScratch: Bool = false) {
        self.options = options; self.countsOutput = countsOutput; self.boundedScratch = boundedScratch; canonical = nil
    }
    /// The RFC 8785 bytes `JSONWritingCursor(value:limits:canonical:)` produces.
    package init(limits: JSONLimits, canonical policy: JSONCanonicalWriter.NumberPolicy) {
        options = .init(limits: limits); countsOutput = true; boundedScratch = false; canonical = policy
    }

    package consuming func write(_ value: JSON, meter: inout JSONWorkMeter) throws -> [UInt8] {
        try meter.retain(JSONLogicalWeights.frame)
        if value.isScalar { try options.interoperability.admitScalarRoot() }
        try writeValue(.json(value), meter: &meter)
        try flush(meter: &meter)
        try meter.release(JSONLogicalWeights.frame)
        return bytes
    }
    /// Writes a Codable encoder's tree as the `JSON` it would materialize into.
    package consuming func write(encoded box: JSONEncodingBox, meter: inout JSONWorkMeter) throws -> [UInt8] {
        try meter.retain(JSONLogicalWeights.frame)
        if case .value(let value) = box.storage, value.isScalar { try options.interoperability.admitScalarRoot() }
        try writeValue(.slot(.box(box)), meter: &meter)
        try flush(meter: &meter)
        try meter.release(JSONLogicalWeights.frame)
        return bytes
    }

    // MARK: Output accounting

    @inline(__always) mutating func reserveScratch(_ additional: Int, meter: inout JSONWorkMeter) throws {
        guard boundedScratch else { return }
        let (needed, overflow) = bytes.count.addingReportingOverflow(additional)
        guard !overflow, additional >= 0 else { throw JSONFailure(.resource, code: .counterOverflow) }
        if needed > charged {
            try meter.retain(UInt64(needed - charged))
            charged = needed
        }
    }
    @inline(__always) private mutating func appendByte(_ byte: UInt8, meter: inout JSONWorkMeter) throws {
        try reserveScratch(1, meter: &meter)
        bytes.append(byte)
    }
    mutating func flushIfNeeded(meter: inout JSONWorkMeter) throws {
        if bytes.count - charged >= Self.flushThreshold { try flush(meter: &meter) }
    }
    /// Charges `charge(.outputBytes)` then `retain(1)` for each uncharged byte, as the cursor does.
    mutating func flush(meter: inout JSONWorkMeter) throws {
        let pending = UInt64(max(0, bytes.count - charged))
        guard pending > 0 else { return }
        guard countsOutput else { try meter.retain(pending); charged = bytes.count; return }
        let fits = min(Self.headroom(meter, .outputBytes), Self.headroom(meter, .retainedBytes))
        if pending <= fits {
            try meter.charge(.outputBytes, pending); try meter.retain(pending)
        } else {
            if fits > 0 { try meter.charge(.outputBytes, fits); try meter.retain(fits) }
            for _ in fits..<pending { try meter.charge(.outputBytes); try meter.retain(1) }
        }
        charged = bytes.count
    }
    /// A removal keeps the scratch buffer's high-water retention available.
    mutating func didRemove() { if !boundedScratch { charged = min(charged, bytes.count) } }
    /// Count moved bytes as owned work, independently of SIMD or memcpy.
    static func moveWork(_ count: Int) -> UInt64 { UInt64(count) }
    /// Ends a document whose bytes were only retained while a Codable model streamed
    /// them: writes the detached trees into their placeholders and charges the output,
    /// failing at the first byte beyond the ceiling as `flush` does.
    consuming func finish(detached: [JSONDetachedEncoding], meter: inout JSONWorkMeter) throws -> [UInt8] {
        if !detached.isEmpty { self.detached = detached; try expand(detached, meter: &meter) }
        try flush(meter: &meter)
        let count = UInt64(bytes.count), fits = Self.headroom(meter, .outputBytes)
        if count <= fits { try meter.charge(.outputBytes, count) }
        else { try meter.charge(.outputBytes, fits); try meter.charge(.outputBytes) }
        return bytes
    }
    private mutating func expand(_ detached: [JSONDetachedEncoding], meter: inout JSONWorkMeter) throws {
        try flush(meter: &meter)
        let source = bytes, sourceReservation = charged
        bytes = []; charged = 0
        let quantum = Int(meter.limits[.cancellationQuantum])
        var start = 0
        // Every detached tree is written once, to completion. Keep the
        // empty traversal stack's capacity for the next tree instead of
        // allocating it anew per marker. Live frames retain/release exactly
        // as in a standalone write, and no frame survives a successful visit.
        var traversal: [Frame] = []
        while start < source.count {
            let end = start + min(quantum, source.count - start)
            // The search stops at the first marker; do not charge the same
            // suffix again for every preceding short marker.
            try meter.checkpoint()
            let mark = source[start..<end].firstIndex(of: 0) ?? end
            try meter.work(UInt64(mark - start) + (mark == end ? 0 : 1))
            if mark > start {
                try meter.work(UInt64(mark - start))
                try reserveScratch(mark - start, meter: &meter)
                bytes.append(contentsOf: source[start..<mark])
            }
            if mark == end { start = end; continue }
            // Only our nine-byte markers contain a literal NUL. The index's
            // bytes are skipped, not searched for additional markers.
            start = mark + JSONDetachedEncoding.placeholderSize
            try meter.work(UInt64(JSONDetachedEncoding.placeholderSize - 1))
            let tree = detached[JSONDetachedEncoding.index(in: source, at: mark)]
            try writeValue(.slot(.box(tree.box)), depth: tree.depth, traversal: &traversal, meter: &meter)
        }
        try meter.release(UInt64(sourceReservation))
    }
    /// Writes one value whose containers indent as at `depth`.
    mutating func write(nested value: JSON, depth: Int, meter: inout JSONWorkMeter) throws {
        try writeValue(.json(value), depth: depth, meter: &meter)
    }
    private static func headroom(_ meter: borrowing JSONWorkMeter, _ metric: JSONResourceMetric) -> UInt64 {
        let limit = meter.limits[metric], used = meter.used(metric)
        return limit > used ? limit - used : 0
    }

    // MARK: Values

    // The insertion-order path borrows the finished box instead of copying
    // inline members into an array or enlarging every traversal frame.
    private enum EncodedMembers {
        case native(JSONEncodingBox)
        case sorted([(JSONKey, JSONEncodingSlot)])

        var count: Int {
            switch self {
            case .native(let box): box.members.count
            case .sorted(let members): members.count
            }
        }
        subscript(position: Int) -> (JSONKey, JSONEncodingSlot) {
            switch self {
            case .native(let box): box.members[position]
            case .sorted(let members): members[position]
            }
        }
    }
    private enum Frame {
        case array([JSON], next: Int, depth: Int)
        case object([JSONMember], next: Int, depth: Int)
        case slots([JSONEncodingSlot], next: Int, depth: Int)
        case scalars(JSONEncodingScalarArray, depth: Int)
        case members(EncodedMembers, next: Int, depth: Int)
        case written([UInt8], next: Int)
    }
    private enum Item {
        case json(JSON)
        case slot(JSONEncodingSlot)
    }

    mutating func newline(_ depth: Int, meter: inout JSONWorkMeter) throws {
        guard let indentation = options.indentation else { return }
        let (units, overflow) = depth.multipliedReportingOverflow(by: indentation)
        guard !overflow, units < Int.max else { throw JSONFailure(.configuration, code: .invalidLimits) }
        try reserveScratch(units + 1, meter: &meter)
        bytes.append(10)
        if boundedScratch {
            let quantum = Int(meter.limits[.cancellationQuantum])
            var remaining = units
            while remaining > 0 {
                let step = min(quantum, remaining)
                try meter.work(UInt64(step))
                bytes.append(contentsOf: repeatElement(options.indentationUnit == .spaces ? 32 : 9, count: step))
                remaining -= step
            }
        } else if units > 0 {
            bytes.append(contentsOf: repeatElement(options.indentationUnit == .spaces ? 32 : 9, count: units))
        }
    }

    private mutating func writeValue(_ root: Item, depth rootDepth: Int = 0, meter: inout JSONWorkMeter) throws {
        var traversal: [Frame] = []
        try writeValue(root, depth: rootDepth, traversal: &traversal, meter: &meter)
    }

    /// The caller supplies an empty stack; a successful traversal empties it.
    /// On failure the entire write terminates, so the stack is never reused
    /// with pending frames or a partly emitted value.
    private mutating func writeValue(_ root: Item, depth rootDepth: Int, traversal stack: inout [Frame],
                                    meter: inout JSONWorkMeter) throws {
        var pending: Item? = root, depth = rootDepth
        while true {
            if let item = pending {
                pending = nil
                try meter.work()
                let value: JSON
                switch item {
                case .json(let json), .slot(.value(let json)): value = json
                case .slot(.scalars(let values)):
                    try appendByte(91, meter: &meter)
                    if values.count == 0 { try appendByte(93, meter: &meter) }
                    else {
                        try meter.retain(JSONLogicalWeights.frame)
                        stack.append(.scalars(values, depth: depth))
                    }
                    try flushIfNeeded(meter: &meter)
                    continue
                case .slot(.written(let source)):
                    try meter.retain(JSONLogicalWeights.frame)
                    stack.append(.written(source, next: 0))
                    continue
                case .slot(.box(let box)):
                    switch box.storage {
                    case .unset: throw EncodingError.invalidValue("unset", .init(codingPath: [], debugDescription: "No value was encoded"))
                    case .value(let json): value = json
                    case .unkeyed(let slots):
                        try appendByte(91, meter: &meter)
                        if slots.isEmpty { try appendByte(93, meter: &meter) }
                        else {
                            try meter.retain(JSONLogicalWeights.frame)
                            stack.append(.slots(slots, next: 0, depth: depth))
                        }
                        try flushIfNeeded(meter: &meter)
                        continue
                    case .keyed:
                        try appendByte(123, meter: &meter)
                        if box.members.isEmpty { try appendByte(125, meter: &meter) }
                        else {
                            let members = try ordered(box, meter: &meter)
                            try meter.retain(JSONLogicalWeights.frame)
                            stack.append(.members(members, next: 0, depth: depth))
                        }
                        try flushIfNeeded(meter: &meter)
                        continue
                    }
                }
                switch value {
                case .null, .boolean, .string, .number: try scalar(value, meter: &meter)
                case .array(let values):
                    try appendByte(91, meter: &meter)
                    if values.isEmpty { try appendByte(93, meter: &meter) }
                    else {
                        try meter.retain(JSONLogicalWeights.frame)
                        stack.append(.array(values, next: 0, depth: depth))
                    }
                case .object(let object):
                    try appendByte(123, meter: &meter)
                    if object.isEmpty { try appendByte(125, meter: &meter) }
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
            case .array(let values, var next, let level):
                // Scalar elements are written in place, without a round trip through the stack.
                while next < values.count, values[next].isScalar {
                    if next > 0 { try appendByte(44, meter: &meter) }
                    try newline(level + 1, meter: &meter)
                    try meter.work(); try scalar(values[next], meter: &meter); try flushIfNeeded(meter: &meter)
                    next += 1
                }
                if next == values.count {
                    try newline(level, meter: &meter); try appendByte(93, meter: &meter)
                    try meter.release(JSONLogicalWeights.frame)
                    continue
                }
                if next > 0 { try appendByte(44, meter: &meter) }
                try newline(level + 1, meter: &meter)
                stack.append(.array(values, next: next + 1, depth: level))
                pending = .json(values[next]); depth = level + 1
            case .object(let members, let next, let level):
                if next == members.count {
                    try newline(level, meter: &meter); try appendByte(125, meter: &meter)
                    try meter.release(JSONLogicalWeights.frame)
                    continue
                }
                if next > 0 { try appendByte(44, meter: &meter) }
                try newline(level + 1, meter: &meter)
                try quoted(members[next].key.string, meter: &meter)
                try appendByte(58, meter: &meter)
                if options.indentation != nil { try appendByte(32, meter: &meter) }
                stack.append(.object(members, next: next + 1, depth: level))
                pending = .json(members[next].value); depth = level + 1
            case .written(let source, var next):
                let quantum = Int(meter.limits[.cancellationQuantum])
                while next < source.count {
                    let end = next + min(quantum, source.count - next)
                    let mark = source[next..<end].firstIndex(of: 0) ?? end
                    try meter.work(UInt64(mark - next) + 1)
                    try reserveScratch(mark - next, meter: &meter)
                    bytes.append(contentsOf: source[next..<mark])
                    next = mark
                    if mark < end {
                        let tree = detached[JSONDetachedEncoding.index(in: source, at: mark)]
                        stack.append(.written(source, next: mark + JSONDetachedEncoding.placeholderSize))
                        pending = .slot(.box(tree.box)); depth = tree.depth
                        break
                    }
                }
                if pending == nil { try meter.release(JSONLogicalWeights.frame); try flushIfNeeded(meter: &meter) }
            case .scalars(let values, let level):
                for index in 0..<values.count {
                    if index > 0 { try appendByte(44, meter: &meter) }
                    try newline(level + 1, meter: &meter)
                    try meter.work(); try scalar(values[index], meter: &meter); try flushIfNeeded(meter: &meter)
                }
                try newline(level, meter: &meter); try appendByte(93, meter: &meter)
                try meter.release(JSONLogicalWeights.frame)
            case .slots(let slots, var next, let level):
                while next < slots.count, case .value(let value) = slots[next], value.isScalar {
                    if next > 0 { try appendByte(44, meter: &meter) }
                    try newline(level + 1, meter: &meter)
                    try meter.work(); try scalar(value, meter: &meter); try flushIfNeeded(meter: &meter)
                    next += 1
                }
                if next == slots.count {
                    try newline(level, meter: &meter); try appendByte(93, meter: &meter)
                    try meter.release(JSONLogicalWeights.frame)
                    continue
                }
                if next > 0 { try appendByte(44, meter: &meter) }
                try newline(level + 1, meter: &meter)
                stack.append(.slots(slots, next: next + 1, depth: level))
                pending = .slot(slots[next]); depth = level + 1
            case .members(let members, let next, let level):
                if next == members.count {
                    try newline(level, meter: &meter); try appendByte(125, meter: &meter)
                    try meter.release(JSONLogicalWeights.frame)
                    continue
                }
                if next > 0 { try appendByte(44, meter: &meter) }
                try newline(level + 1, meter: &meter)
                try quoted(members[next].0.string, meter: &meter)
                try appendByte(58, meter: &meter)
                if options.indentation != nil { try appendByte(32, meter: &meter) }
                stack.append(.members(members, next: next + 1, depth: level))
                pending = .slot(members[next].1); depth = level + 1
            }
        }
    }

    /// Writes a null, Boolean, string or number value.
    private mutating func scalar(_ value: JSON, meter: inout JSONWorkMeter) throws {
        switch value {
        case .null: try appendByte(110, meter: &meter); try appendByte(117, meter: &meter); try appendByte(108, meter: &meter); try appendByte(108, meter: &meter)
        case .boolean(true): try appendByte(116, meter: &meter); try appendByte(114, meter: &meter); try appendByte(117, meter: &meter); try appendByte(101, meter: &meter)
        case .boolean(false): try appendByte(102, meter: &meter); try appendByte(97, meter: &meter); try appendByte(108, meter: &meter); try appendByte(115, meter: &meter); try appendByte(101, meter: &meter)
        case .string(let text): try quoted(text, meter: &meter)
        case .number(let number): try self.number(number, meter: &meter)
        case .array, .object: preconditionFailure("not a scalar")
        }
    }

    /// Keys sort by unsigned UTF-8 byte order, which is Unicode scalar order. Keys in
    /// one object are distinct, so the order is total and stability does not matter.
    private func ordered(_ object: JSONObject, meter: inout JSONWorkMeter) throws -> [JSONMember] {
        guard options.keyOrder == .scalar || canonical != nil else { return object.members }
        let count = UInt64(object.count)
        try meter.retain(count * JSONLogicalWeights.member)
        // A comparison sort makes about n log2 n comparisons.
        try meter.work(count * UInt64(max(1, UInt64.bitWidth - count.leadingZeroBitCount)))
        // RFC 8785 section 3.2.3 orders keys by their UTF-16 code units.
        let sorted = canonical == nil
            ? object.members.sorted { $0.key.string.utf8.lexicographicallyPrecedes($1.key.string.utf8) }
            : object.members.sorted { $0.key.string.utf16.lexicographicallyPrecedes($1.key.string.utf16) }
        try meter.release(count * JSONLogicalWeights.member)
        return sorted
    }

    private func ordered(_ box: JSONEncodingBox, meter: inout JSONWorkMeter) throws -> EncodedMembers {
        guard options.keyOrder == .scalar else { return .native(box) }
        let count = UInt64(box.members.count)
        try meter.retain(count * JSONLogicalWeights.member)
        try meter.work(count * UInt64(max(1, UInt64.bitWidth - count.leadingZeroBitCount)))
        let sorted = box.members.sorted { $0.0.string.utf8.lexicographicallyPrecedes($1.0.string.utf8) }
        try meter.release(count * JSONLogicalWeights.member)
        return .sorted(sorted)
    }

    mutating func quoted(_ text: String, meter: inout JSONWorkMeter) throws {
        if boundedScratch { try quotedScratch(text, meter: &meter); return }
        let utf8 = text.utf8
        try meter.work(UInt64(utf8.count))
        try options.interoperability.admit(text: utf8, meter: &meter)
        bytes.append(34)
        // Copy the text as one run (a memcpy for native strings), then scan the copy:
        // indexing an array is cheaper per byte than iterating a String's UTF-8 view.
        let start = bytes.count
        bytes.append(contentsOf: utf8)
        let end = bytes.count
        var index = JSONSWAR.unescapedRun(bytes, from: start, end: end)
        while index < end {
            let byte = bytes[index]
            if byte < 32 || byte == 34 || byte == 92 { break }
            index &+= 1
        }
        if index < end {
            // Keep the clean prefix and escape from the first byte that needs it.
            bytes.removeLast(end - index)
            for byte in utf8.dropFirst(index - start) {
                switch byte {
                case 34, 92: bytes.append(92); bytes.append(byte)
                case 8 where canonical != nil: bytes.append(92); bytes.append(98)
                case 9 where canonical != nil: bytes.append(92); bytes.append(116)
                case 10 where canonical != nil: bytes.append(92); bytes.append(110)
                case 12 where canonical != nil: bytes.append(92); bytes.append(102)
                case 13 where canonical != nil: bytes.append(92); bytes.append(114)
                case 0...31:
                    bytes.append(contentsOf: [92, 117, 48, 48, Self.hex[Int(byte >> 4)], Self.hex[Int(byte & 15)]])
                default: bytes.append(byte)
                }
            }
        }
        bytes.append(34)
        try flushIfNeeded(meter: &meter)
    }
    /// Scratch output is still mutable: reserve the byte capacity before each
    /// growth, and keep string scans bounded by the meter's cancellation quantum.
    private mutating func quotedScratch(_ text: String, meter: inout JSONWorkMeter) throws {
        let utf8 = text.utf8
        try options.interoperability.admit(text: utf8, meter: &meter)
        try appendByte(34, meter: &meter)
        let quantum = Int(meter.limits[.cancellationQuantum]), count = utf8.count
        if count <= quantum {
            if count > 0 { try quotedBlock(utf8, count: count, meter: &meter) }
        } else {
            var cursor = utf8.startIndex
            while cursor < utf8.endIndex {
                let end = utf8.index(cursor, offsetBy: quantum, limitedBy: utf8.endIndex) ?? utf8.endIndex
                let block = utf8[cursor..<end]
                try quotedBlock(block, count: block.count, meter: &meter)
                cursor = end
            }
        }
        try appendByte(34, meter: &meter)
    }
    /// Appends at most one cancellation quantum of a string's bytes.
    @inline(__always)
    private mutating func quotedBlock(_ block: some Collection<UInt8>, count: Int, meter: inout JSONWorkMeter) throws {
        try meter.work(UInt64(count))
        try reserveScratch(count, meter: &meter)
        let start = bytes.count
        bytes.append(contentsOf: block)
        let stop = bytes.count
        var index = JSONSWAR.unescapedRun(bytes, from: start, end: stop)
        while index < stop {
            let byte = bytes[index]
            if byte < 32 || byte == 34 || byte == 92 { break }
            index += 1
        }
        guard index < stop else { return }
        bytes.removeLast(stop - index)
        // Bound the escape loop to this already admitted chunk.
        try meter.work(UInt64(stop - index))
        for byte in block.dropFirst(index - start) {
            switch byte {
            case 34, 92:
                try reserveScratch(2, meter: &meter)
                bytes.append(92); bytes.append(byte)
            case 0...31:
                try reserveScratch(6, meter: &meter)
                bytes.append(contentsOf: [92, 117, 48, 48, Self.hex[Int(byte >> 4)], Self.hex[Int(byte & 15)]])
            default: try appendByte(byte, meter: &meter)
            }
        }
    }
    private static let hex: [UInt8] = Array("0123456789abcdef".utf8)

    mutating func number(_ number: JSONNumber, meter: inout JSONWorkMeter) throws {
        if let policy = canonical {
            let text = try number.canonicalText(policy: policy, meter: &meter)
            try meter.work(UInt64(text.utf8.count)); bytes.append(contentsOf: text.utf8); return
        }
        try options.interoperability.admit(number: number, meter: &meter)
        if options.numberStyle == .preserved, let lexeme = number.originalLexeme {
            try meter.work(UInt64(lexeme.utf8.count))
            try reserveScratch(lexeme.utf8.count, meter: &meter)
            bytes.append(contentsOf: lexeme.utf8); return
        }
        // Normalized spelling (also for preserved style without a lexeme); plain
        // constructed integers need no separate rule, as they already print plain.
        let start = bytes.count
        if boundedScratch {
            guard let count = Int(exactly: number.normalizedByteCount) else { throw JSONFailure(.resource, code: .counterOverflow) }
            try reserveScratch(count, meter: &meter)
        }
        number.appendNormalized(to: &bytes)
        try meter.work(UInt64(bytes.count - start))
    }
}

extension JSON {
    /// Whether this is a null, Boolean, string or number value.
    @inline(__always)
    var isScalar: Bool {
        switch self {
        case .array, .object: false
        default: true
        }
    }
}
