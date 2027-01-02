// SPDX-License-Identifier: Apache-2.0
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// A tree that a caller may fill at any time (`nestedContainer`, `superEncoder`), kept
/// beside the streamed bytes. A placeholder marks its place there: a NUL byte, which
/// JSON text never contains, and the tree's index. It moves with the bytes around it
/// when members are sorted or replaced, and the finished document expands it.
struct JSONDetachedEncoding {
    let box: JSONEncodingBox
    let depth: Int
    static let placeholderSize = 9
    static func appendPlaceholder(_ index: Int, to bytes: inout [UInt8]) {
        bytes.append(0)
        for shift in 0..<8 { bytes.append(UInt8(truncatingIfNeeded: UInt64(index) >> UInt64(shift * 8))) }
    }
    static func index(in bytes: [UInt8], at mark: Int) -> Int {
        var value: UInt64 = 0
        for shift in 0..<8 { value |= UInt64(bytes[mark + 1 + shift]) << UInt64(shift * 8) }
        return Int(value)
    }
}

/// The document one `JSONWriter.encode` call writes: Codable containers append their
/// members and elements to its buffer in call order, without a value tree.
///
/// Nested values stream too. Only when a caller keeps a child's encoder or container, or
/// writes to an outer container while an inner value encodes, do the bytes written so far
/// move into a mutable tree (`JSONStreamEncoder.convert`), without replaying caller code.
/// Like `JSONCodingState`, it is confined to one invocation and every access is a short
/// synchronous borrow, so its stored properties skip dynamic exclusivity tracking.
final class JSONStreamWriter {
    /// One written member of an open object.
    struct Member {
        var fingerprint: UInt64
        /// Offset of the quoted key.
        var start: Int
        /// Offset of the value.
        var value: Int
    }
    let state: JSONCodingState
    let sortsKeys: Bool
    let keySeparatorSize: Int
    let seed: UInt64
    /// Every shortest binary64 and 64-bit integer spelling fits the number ceilings.
    private let admitsMachineNumbers: Bool
    @exclusivity(unchecked) private var storedOutput: JSONBufferWriter
    var output: JSONBufferWriter {
        _read { yield unsafe storedOutput }
        _modify { yield unsafe &storedOutput }
    }
    /// The members of all open objects, innermost last.
    @exclusivity(unchecked) private var storedMembers: [Member] = []
    var members: [Member] {
        _read { yield unsafe storedMembers }
        _modify { yield unsafe &storedMembers }
    }
    /// The decoded names of `members`, kept only for sorted output.
    var names: [String] = []
    private var detached: [JSONDetachedEncoding] = []
    /// Finished encoders kept for reuse, one per depth. They point to this writer, so
    /// `encode` drops them at the end.
    @exclusivity(unchecked) private var storedSpares: [JSONStreamEncoder?] = []
    private var spares: [JSONStreamEncoder?] {
        _read { yield unsafe storedSpares }
        _modify { yield unsafe &storedSpares }
    }
    private init(options: JSONWritingOptions, state: JSONCodingState, seed: UInt64?) {
        self.state = state
        sortsKeys = options.keyOrder == .scalar
        keySeparatorSize = options.indentation == nil ? 1 : 2
        self.seed = seed ?? UInt64.random(in: .min ... .max)
        let limits = state.meter.limits
        admitsMachineNumbers = limits[.numberDigits] >= 20 && limits[.absoluteExponent] >= 400
        unsafe storedOutput = JSONBufferWriter(options: options, countsOutput: false, boundedScratch: true)
        // Small documents then grow neither buffer. Later growth is admitted as it happens.
        if limits[.retainedBytes] >= 1 << 16 {
            let size = 480
            if (try? output.reserveScratch(size, meter: &state.meter)) != nil { output.bytes.reserveCapacity(size) }
            members.reserveCapacity(16)
        }
    }

    static func encode<T: Encodable>(_ value: T, options: JSONWritingOptions, state: JSONCodingState, seed: UInt64? = nil) throws -> [UInt8] {
        if let indentation = options.indentation, !(0...8).contains(indentation) { throw JSONFailure(.configuration, code: .invalidLimits) }
        try state.check()
        let stream = JSONStreamWriter(options: options, state: state, seed: seed)
        defer { stream.spares = []; state.endSpareEncoders() }
        let root = JSONStreamEncoder(stream: stream)
        try root.encode(value)
        try state.check()
        try root.close()
        try state.check()
        let bytes = try stream.finish()
        try state.check()
        return bytes
    }
    private func finish() throws -> [UInt8] {
        var output = JSONBufferWriter(options: output.options, countsOutput: false, boundedScratch: true)
        swap(&output, &self.output)
        return try output.finish(detached: detached, meter: &state.meter)
    }

    func takeSpare(depth: Int) -> JSONStreamEncoder? {
        guard depth < spares.count, let spare = spares[depth] else { return nil }
        spares[depth] = nil
        return spare
    }
    func keepSpare(_ encoder: JSONStreamEncoder) {
        while spares.count <= encoder.depth { spares.append(nil) }
        spares[encoder.depth] = encoder
    }

    // MARK: Values

    /// Leaves a place for `box`, which the caller may fill later.
    func detach(_ box: JSONEncodingBox, depth: Int) throws {
        try state.meter.retain(JSONLogicalWeights.node + JSONLogicalWeights.arraySlot)
        try output.reserveScratch(JSONDetachedEncoding.placeholderSize, meter: &state.meter)
        JSONDetachedEncoding.appendPlaceholder(detached.count, to: &output.bytes)
        detached.append(.init(box: box, depth: depth))
    }
    func null() throws {
        try scalar()
        try output.reserveScratch(4, meter: &state.meter)
        output.bytes.append(110); output.bytes.append(117); output.bytes.append(108); output.bytes.append(108)
    }
    func boolean(_ value: Bool) throws {
        try scalar()
        try output.reserveScratch(value ? 4 : 5, meter: &state.meter)
        if value { output.bytes.append(116); output.bytes.append(114); output.bytes.append(117); output.bytes.append(101) }
        else { output.bytes.append(102); output.bytes.append(97); output.bytes.append(108); output.bytes.append(115); output.bytes.append(101) }
    }
    @inline(__always) private func scalar() throws { try state.meter.work(); try state.meter.charge(.nodes) }
    func string(_ text: String) throws {
        let count = UInt64(text.utf8.count)
        try scalar()
        try state.meter.require(.stringBytes, count); try state.meter.charge(.aggregateTextBytes, count)
        try output.quoted(text, meter: &state.meter)
    }
    func integer<T: FixedWidthInteger>(_ value: T) throws {
        guard admitsMachineNumbers, let magnitude = UInt64(exactly: value.magnitude), magnitude < SmallDecimal.coefficientLimit else {
            try json(.number(JSONNumber(integer: value)), depth: 0); return
        }
        try scalar()
        // Admission charges normalized coefficient digits, not printed zeroes.
        let digits = JSONASCIIDigits(magnitude)
        var coefficient = magnitude, normalizedDigits = digits.count
        while coefficient != 0 && coefficient % 10 == 0 { coefficient /= 10; normalizedDigits -= 1 }
        try state.meter.work(UInt64(normalizedDigits), subsystem: .numericWorkUnits)
        let start = output.bytes.count
        try output.reserveScratch(digits.count + (value < 0 ? 1 : 0), meter: &state.meter)
        if value < 0 { output.bytes.append(45) }
        digits.append(to: &output.bytes)
        try finishNumber(from: start)
    }
    /// Writes a number that `writesDirectly` accepts.
    func floating(_ value: Double) throws {
        // Subnormal numbers have no inline shortest digits; they take the exact path.
        guard let small = SmallDecimal(shortest: value) else {
            try json(JSONNativeEncoder.floating(value, state: state, path: { [] }), depth: 0); return
        }
        try scalar()
        try state.meter.work(UInt64(small.digitCount), subsystem: .numericWorkUnits)
        let start = output.bytes.count
        let number = JSONNumber(small: small)
        try output.reserveScratch(Int(number.normalizedByteCount), meter: &state.meter)
        number.appendNormalized(to: &output.bytes)
        try finishNumber(from: start)
    }
    @inline(__always) private func finishNumber(from start: Int) throws {
        try state.meter.work(UInt64(output.bytes.count &- start))
        try output.flushIfNeeded(meter: &state.meter)
    }
    /// Whether `floating` may write `value`: nonfinite values need the coding strategy and
    /// negative zero keeps its sign as a lexeme.
    @inline(__always) func writesDirectly(_ value: Double) -> Bool {
        admitsMachineNumbers && value.isFinite && !(value == 0 && value.sign == .minus)
    }
    /// Admits and writes a finished value at container level `depth`.
    func json(_ value: JSON, depth: Int) throws {
        try JSONAdmission.value(value, meter: &state.meter)
        try output.write(nested: value, depth: depth, meter: &state.meter)
    }
}

/// Where a member or element goes once its value is written.
struct JSONStreamSlot {
    /// The earlier member with the same key, whose value the new one replaces; -1 without one.
    var replaced = -1
    /// Offset of a replacing value.
    var start = 0
}

/// The encoder `JSONWriter.encode` hands to `encode(to:)`. It writes in call order while it
/// is the innermost open encoder. Any other use within the invocation (through a container
/// kept after its value ended, or of an outer container while an inner value encodes)
/// continues in `late`, a tree with the same members in the same place.
package final class JSONStreamEncoder: Encoder {
    enum Phase { case unset, value, object, array }
    let stream: JSONStreamWriter
    package let state: JSONCodingState
    let depth: Int
    // Changed only by the synchronous calls of one invocation, as in `JSONNativeEncoder`.
    @exclusivity(unchecked) private var storedParent: JSONStreamEncoder?
    @exclusivity(unchecked) private var storedPathKey: JSONEncodingPathKey = .root
    @exclusivity(unchecked) private var storedChild: JSONStreamEncoder?
    @exclusivity(unchecked) private var storedSlot = JSONStreamSlot()
    @exclusivity(unchecked) private var storedStart = 0
    @exclusivity(unchecked) private var storedPhase = Phase.unset
    @exclusivity(unchecked) private var storedCount = 0
    @exclusivity(unchecked) private var storedBase = 0
    @exclusivity(unchecked) private var storedOpen = true
    @exclusivity(unchecked) private var storedLate: JSONNativeEncoder?
    @exclusivity(unchecked) private var storedTable: [Int32] = []
    private var parent: JSONStreamEncoder? { get { unsafe storedParent } set { unsafe storedParent = newValue } }
    private var pathKey: JSONEncodingPathKey { get { unsafe storedPathKey } set { unsafe storedPathKey = newValue } }
    /// The child whose `encode(to:)` is running, and the place of its value. Nothing else
    /// in the library refers to it, so another reference after the call is the caller's.
    private var child: JSONStreamEncoder? { get { unsafe storedChild } set { unsafe storedChild = newValue } }
    private var slot: JSONStreamSlot { get { unsafe storedSlot } set { unsafe storedSlot = newValue } }
    /// Offset of this encoder's value.
    private var start: Int { get { unsafe storedStart } set { unsafe storedStart = newValue } }
    /// The tree that continues this encoder's value once it can no longer stream.
    private var late: JSONNativeEncoder? { get { unsafe storedLate } set { unsafe storedLate = newValue } }
    private var phase: Phase { get { unsafe storedPhase } set { unsafe storedPhase = newValue } }
    /// Members or elements so far.
    var elementCount: Int { late?.box.unkeyedCount ?? count }
    private(set) var count: Int { get { unsafe storedCount } set { unsafe storedCount = newValue } }
    /// The first of this object's members in `stream.members`.
    private var base: Int { get { unsafe storedBase } set { unsafe storedBase = newValue } }
    /// False while a child encodes, after this value ended, and once `late` continues it.
    private(set) var open: Bool { get { unsafe storedOpen } set { unsafe storedOpen = newValue } }
    /// Open-addressing slots with member positions, for objects of more than `linearMembers`.
    private var table: [Int32] {
        _read { yield unsafe storedTable }
        _modify { yield unsafe &storedTable }
    }
    private static let linearMembers = 16

    init(stream: JSONStreamWriter) { self.stream = stream; state = stream.state; depth = 0 }
    private init(childOf parent: JSONStreamEncoder) { stream = parent.stream; state = parent.state; depth = parent.depth + 1 }

    package var userInfo: [CodingUserInfoKey: Any] { state.bridgedUserInfo }
    package var codingPath: [any CodingKey] { path(appending: nil) }
    func path(appending child: JSONEncodingPathKey?) -> [any CodingKey] {
        var keys: [any CodingKey] = []
        if let child { JSONNativeEncoder.append(child, to: &keys) }
        var node: JSONStreamEncoder? = self
        while let current = node { JSONNativeEncoder.append(current.pathKey, to: &keys); node = current.parent }
        return keys.reversed()
    }
    @inline(__always) private func admitUse() throws {
        try state.checkFailure()
        if !open { try misuse() }
    }
    /// An encoder used after the document ended has no place left. The failure ends the
    /// operation even if the caller catches it.
    @inline(never) private func misuse() throws {
        let failure = EncodingError.invalidValue("encoder", .init(codingPath: codingPath,
            debugDescription: "Encoder used outside its encode(to:) call"))
        state.latch { throw failure }
        throw failure
    }

    // MARK: Trees

    /// The tree that continues this encoder while it is not open.
    @inline(never) func native() throws -> JSONNativeEncoder {
        try state.checkFailure()
        if late == nil {
            if child == nil { try misuse() }
            try convert()
        }
        return late!
    }
    /// `native()` for calls that cannot throw: the failure ends the operation later.
    func latchedNative() -> JSONNativeEncoder {
        var tree: JSONNativeEncoder?
        state.latch { tree = try native() }
        return tree ?? JSONNativeEncoder(detached: JSONEncodingBox(), state: state, path: codingPath, depth: depth)
    }
    /// Moves this value from the streamed bytes into a tree at the same place. Finished
    /// members keep their bytes, which already have their final spelling and indentation.
    /// A running child moves first, so its value is a placeholder among those bytes.
    private func convert() throws {
        if let child, child.late == nil, child.phase != .value { try child.convert() }
        let box = JSONEncodingBox(), size = stream.output.bytes.count - start
        try state.meter.work(UInt64(size)); try state.meter.retain(UInt64(size))
        switch phase {
        case .unset, .value: break
        case .object: try moveMembers(to: box)
        case .array: try moveElements(to: box)
        }
        if phase != .unset { try state.meter.release(JSONLogicalWeights.frame) }
        stream.output.bytes.removeLast(size); stream.output.didRemove()
        try stream.detach(box, depth: depth)
        late = JSONNativeEncoder(detached: box, state: state, path: codingPath, depth: depth)
        open = false
    }
    private func moveMembers(to box: JSONEncodingBox) throws {
        box.storage = .keyed
        let separator = count > 1 ? try separatorSize() : 0
        // A running child's value may stand behind the members, to replace an earlier one.
        let replaced = child == nil ? -1 : slot.replaced
        let end = replaced >= 0 ? slot.start : stream.output.bytes.count
        for position in 0..<count {
            let member = stream.members[base + position]
            let valueEnd = position + 1 < count ? stream.members[base + position + 1].start - separator : end
            let value = position == replaced ? stream.output.bytes[slot.start...] : stream.output.bytes[member.value..<valueEnd]
            let name = try stream.sortsKeys ? stream.names[base + position] : name(quoted: stream.output.bytes[member.start..<member.value - stream.keySeparatorSize])
            try box.setKeyedMember(JSONKey(name, meter: &state.meter), slot: .written(Array(value)), meter: &state.meter)
        }
        try releaseMembers()
    }
    private func name(quoted bytes: ArraySlice<UInt8>) throws -> String {
        if !bytes.contains(92) { return String(decoding: bytes.dropFirst().dropLast(), as: UTF8.self) }
        guard case .string(let name) = try JSONParser(options: .init(limits: state.meter.limits)).parse(bytes) else {
            throw JSONFailure(.configuration, code: .invalidOperation)
        }
        return name
    }
    private func moveElements(to box: JSONEncodingBox) throws {
        box.storage = .unkeyed([])
        guard count > 0 else { return }
        let bytes = stream.output.bytes, gap = try separatorSize() - 1
        var from = start + 1 + gap, index = from, level = 0
        while index < bytes.count {
            switch bytes[index] {
            case 0: index += JSONDetachedEncoding.placeholderSize; continue
            case 34:
                index += 1
                while bytes[index] != 34 { index += bytes[index] == 92 ? 2 : 1 }
            case 91, 123: level += 1
            case 93, 125: level -= 1
            case 44 where level == 0:
                box.append(.written(Array(bytes[from..<index])))
                from = index + 1 + gap; index = from; continue
            default: break
            }
            index += 1
        }
        box.append(.written(Array(bytes[from...])))
        try state.meter.retain(UInt64(count) * JSONLogicalWeights.arraySlot)
    }
    /// Drops the finished object's members from the writer.
    private func releaseMembers() throws {
        if count > 0 {
            stream.members.removeLast(count)
            if stream.sortsKeys { stream.names.removeLast(count) }
            try state.meter.release(UInt64(count) * JSONLogicalWeights.member)
        }
        if !table.isEmpty {
            try state.meter.release(UInt64(table.count) * 4)
            table.removeAll(keepingCapacity: false)
        }
    }

    // MARK: Containers

    private func begin(_ requested: Phase) {
        state.latch {
            try state.check(); try admitUse()
            if phase == requested { return }
            guard phase == .unset else {
                throw EncodingError.invalidValue("container", .init(codingPath: codingPath, debugDescription: "Conflicting containers"))
            }
            try state.meter.charge(.nodes); try state.meter.retain(JSONLogicalWeights.frame)
            phase = requested; count = 0; base = stream.members.count
            try stream.output.reserveScratch(1, meter: &state.meter)
            stream.output.bytes.append(requested == .object ? 123 : 91)
        }
    }
    package func container<Key: CodingKey>(keyedBy type: Key.Type) -> KeyedEncodingContainer<Key> {
        if !open { return latchedNative().container(keyedBy: type) }
        begin(.object)
        return KeyedEncodingContainer(JSONStreamKeyedContainer<Key>(encoder: self))
    }
    package func unkeyedContainer() -> any UnkeyedEncodingContainer {
        if !open { return latchedNative().unkeyedContainer() }
        begin(.array)
        return JSONStreamUnkeyedContainer(encoder: self)
    }
    package func singleValueContainer() -> any SingleValueEncodingContainer {
        if !open { return latchedNative().singleValueContainer() }
        return JSONStreamSingleContainer(encoder: self)
    }

    /// Ends this encoder's value. A value that never came fails when the document is
    /// finished, unless a later member with the same key replaces it. A value that the
    /// caller may still add to (`kept`) becomes a tree; a scalar takes no additions.
    func close(kept: Bool = false) throws {
        if late != nil || phase == .value { return }
        if kept || phase == .unset { try convert(); return }
        defer { open = false }
        switch phase {
        case .value, .unset: return
        case .array:
            if count > 0 { try stream.output.newline(depth, meter: &stream.state.meter) }
            try stream.output.reserveScratch(1, meter: &state.meter)
            stream.output.bytes.append(93)
        case .object:
            if count > 0 {
                if stream.sortsKeys, count > 1 { try sortMembers() }
                try releaseMembers()
                try stream.output.newline(depth, meter: &stream.state.meter)
            }
            try stream.output.reserveScratch(1, meter: &state.meter)
            stream.output.bytes.append(125)
        }
        try state.meter.release(JSONLogicalWeights.frame)
        try stream.output.flushIfNeeded(meter: &state.meter)
    }
    /// Reorders the members by unsigned UTF-8 key order, the writer's scalar key order.
    private func sortMembers() throws {
        let range = base..<base + count
        let sortedAlready = try zip(range, range.dropFirst()).allSatisfy {
            try precedes(stream.names[$0], stream.names[$1])
        }
        if sortedAlready { return }
        let regionStart = stream.members[base].start, end = stream.output.bytes.count
        let members = UInt64(count), scratch = members * JSONLogicalWeights.member + UInt64(end - regionStart)
        try state.meter.retain(scratch)
        try state.meter.work(members * UInt64(max(1, UInt64.bitWidth - members.leadingZeroBitCount)) + JSONBufferWriter.moveWork(end - regionStart))
        let order = try range.sorted { try precedes(stream.names[$0], stream.names[$1]) }
        // Every separator is the comma and indentation in front of the second member.
        let second = stream.members[base + 1].start
        let separatorSize = try separatorSize()
        let separator = stream.output.bytes[(second - separatorSize)..<second]
        var sorted: [UInt8] = []
        sorted.reserveCapacity(end - regionStart)
        for (position, member) in order.enumerated() {
            if position > 0 { sorted.append(contentsOf: separator) }
            let memberEnd = member + 1 < range.upperBound ? stream.members[member + 1].start - separatorSize : end
            sorted.append(contentsOf: stream.output.bytes[stream.members[member].start..<memberEnd])
        }
        stream.output.bytes.replaceSubrange(regionStart..., with: sorted)
        try state.meter.release(scratch)
    }
    private func precedes(_ lhs: String, _ rhs: String) throws -> Bool {
        let quantum = Int(state.meter.limits[.cancellationQuantum])
        let compared = min(lhs.utf8.count, rhs.utf8.count)
        if compared <= quantum {
            try state.meter.work(UInt64(compared) + 1)
            return lhs.utf8.lexicographicallyPrecedes(rhs.utf8)
        }
        var a = lhs.utf8.makeIterator(), b = rhs.utf8.makeIterator()
        var remaining = compared
        while remaining > 0 {
            let step = min(quantum, remaining)
            try state.meter.work(UInt64(step))
            for _ in 0..<step {
                let x = a.next()!, y = b.next()!
                if x != y { return x < y }
            }
            remaining -= step
        }
        return lhs.utf8.count < rhs.utf8.count
    }
    /// The bytes between two members: a comma and any indentation.
    private func separatorSize() throws -> Int {
        guard let indentation = stream.output.options.indentation else { return 1 }
        let (units, overflow) = (depth + 1).multipliedReportingOverflow(by: indentation)
        guard !overflow else { throw JSONFailure(.configuration, code: .invalidLimits) }
        return 2 + units
    }

    // MARK: Members and elements

    /// Writes the separator and key of the next member.
    func beginMember(_ name: String) throws -> JSONStreamSlot {
        let stream = stream, position = count
        try admitUse()
        guard phase == .object else { throw JSONFailure(.configuration, code: .invalidOperation) }
        if position == 0 { try state.meter.require(.maxDepth, UInt64(depth) + 1) }
        let mark = stream.output.bytes.count
        if position > 0 {
            try stream.output.reserveScratch(1, meter: &state.meter)
            stream.output.bytes.append(44)
        }
        try stream.output.newline(depth + 1, meter: &stream.state.meter)
        let start = stream.output.bytes.count
        try stream.output.quoted(name, meter: &state.meter)
        let end = stream.output.bytes.count
        // Equality uses exact bytes; the internal hash need only be consistent
        // for equal keys, so large keys can mix independent bounded chunks.
        let quantum = Int(state.meter.limits[.cancellationQuantum])
        var fingerprint = stream.seed, cursor = start
        while cursor < end {
            let stop = cursor + min(quantum, end - cursor)
            try state.meter.work(UInt64(stop - cursor))
            fingerprint = JSONSWAR.fingerprint(stream.output.bytes, from: cursor, to: stop, seed: fingerprint)
            cursor = stop
        }
        if let earlier = try find(fingerprint, start, end) {
            stream.output.bytes.removeLast(end - mark); stream.output.didRemove()
            return .init(replaced: earlier, start: mark)
        }
        try state.meter.require(.objectMembers, UInt64(position) + 1)
        try state.meter.retain(JSONLogicalWeights.member)
        try stream.output.reserveScratch(stream.keySeparatorSize, meter: &state.meter)
        stream.output.bytes.append(58)
        if stream.keySeparatorSize == 2 { stream.output.bytes.append(32) }
        stream.members.append(.init(fingerprint: fingerprint, start: start, value: end + stream.keySeparatorSize))
        if stream.sortsKeys { stream.names.append(name) }
        count = position + 1
        if position >= Self.linearMembers { try index(fingerprint, position: position) }
        return .init()
    }
    /// The position of the member whose quoted key equals `bytes[start..<end]`.
    private func find(_ fingerprint: UInt64, _ start: Int, _ end: Int) throws -> Int? {
        let count = count, base = base
        if count <= Self.linearMembers {
            guard count > 0 else { return nil }
            try state.meter.work(UInt64(count))
            for position in 0..<count where stream.members[base + position].fingerprint == fingerprint {
                if try sameKey(base + position, start, end) { return position }
            }
            return nil
        }
        let mask = table.count - 1
        var slot = Int(truncatingIfNeeded: fingerprint) & mask
        while true {
            try state.meter.work()
            let position = Int(table[slot])
            if position < 0 { return nil }
            if stream.members[base + position].fingerprint == fingerprint, try sameKey(base + position, start, end) { return position }
            slot = (slot + 1) & mask
        }
    }
    private func sameKey(_ member: Int, _ start: Int, _ end: Int) throws -> Bool {
        let member = stream.members[member]
        guard member.value - stream.keySeparatorSize - member.start == end - start else { return false }
        let output = stream.output.bytes
        let quantum = Int(state.meter.limits[.cancellationQuantum])
        var offset = 0
        while offset < end - start {
            let step = min(quantum, end - start - offset)
            try state.meter.work(UInt64(step))
            let a = member.start + offset, b = start + offset
            if !output[a..<a + step].elementsEqual(output[b..<b + step]) { return false }
            offset += step
        }
        return true
    }
    /// Adds a member that `find` reported absent to the table, which stays at most half full.
    private func index(_ fingerprint: UInt64, position: Int) throws {
        if position == Self.linearMembers || (position + 1) * 2 > table.count {
            guard position < Int(Int32.max) / 4 else { throw JSONFailure(.resource, code: .counterOverflow) }
            let size = position == Self.linearMembers ? 64 : table.count * 2
            if size > table.count { try state.meter.retain(UInt64(size - table.count) * 4) }
            table.removeAll(keepingCapacity: true)
            let quantum = Int(state.meter.limits[.cancellationQuantum])
            var remaining = size
            while remaining > 0 {
                let step = min(quantum, remaining)
                try state.meter.work(UInt64(step))
                table.append(contentsOf: repeatElement(-1, count: step))
                remaining -= step
            }
            for earlier in 0..<position { try place(stream.members[base + earlier].fingerprint, earlier) }
        }
        try place(fingerprint, position)
    }
    private func place(_ fingerprint: UInt64, _ position: Int) throws {
        let mask = table.count - 1
        var slot = Int(truncatingIfNeeded: fingerprint) & mask
        while table[slot] >= 0 { try state.meter.work(); slot = (slot + 1) & mask }
        try state.meter.work()
        table[slot] = Int32(truncatingIfNeeded: position)
    }
    /// Writes the separator before the next element.
    func beginElement() throws -> JSONStreamSlot {
        try admitUse()
        guard phase == .array else { throw JSONFailure(.configuration, code: .invalidOperation) }
        let position = count
        if position == 0 { try state.meter.require(.maxDepth, UInt64(depth) + 1) }
        try state.meter.require(.arrayItems, UInt64(position) + 1)
        if position > 0 {
            try stream.output.reserveScratch(1, meter: &state.meter)
            stream.output.bytes.append(44)
        }
        try stream.output.newline(depth + 1, meter: &stream.state.meter)
        count = position + 1
        return .init()
    }
    @inline(__always) func end(_ slot: JSONStreamSlot) throws {
        if slot.replaced >= 0 { try replace(slot) }
    }
    /// Moves a repeated key's value, written at the end, over the member's earlier value:
    /// the last value wins at the first position.
    private func replace(_ slot: JSONStreamSlot) throws {
        let member = base + slot.replaced, last = base + count - 1
        let from = stream.members[member].value
        let to = member < last ? stream.members[member + 1].start - (try separatorSize()) : slot.start
        let valueCount = stream.output.bytes.count - slot.start
        // Admit the temporary copy and offset updates before allocating or moving.
        try state.meter.retain(UInt64(valueCount))
        try state.meter.work(JSONBufferWriter.moveWork(stream.output.bytes.count - from))
        let value = Array(stream.output.bytes[slot.start...])
        try state.meter.checkpoint()
        stream.output.bytes.removeLast(value.count)
        stream.output.bytes.replaceSubrange(from..<to, with: value)
        try state.meter.checkpoint()
        stream.output.didRemove()
        let shift = value.count - (to - from)
        if member < last {
            for later in (member + 1)...last {
                try state.meter.work()
                stream.members[later].start += shift
                stream.members[later].value += shift
            }
        }
        try state.meter.release(UInt64(valueCount))
    }

    // MARK: Values

    /// Stores this encoder's one value; throws without writing when it already has one.
    private func beginValue(_ payload: @autoclosure () throws -> JSON) throws {
        try admitUse()
        guard phase == .unset else {
            // The tree admits the attempted JSON value before reporting the
            // conflict. Construct its payload only on this exceptional path.
            let value = try payload()
            try state.check()
            try JSONNativeEncoder.admitElements(of: value, below: depth, state: state)
            try JSONAdmission.value(value, meter: &state.meter, owned: true)
            throw EncodingError.invalidValue(value, .init(codingPath: codingPath, debugDescription: "Value encoded twice"))
        }
        phase = .value
    }
    package func set(_ value: JSON) throws {
        if !open { try native().set(value); return }
        try state.check(); try JSONNativeEncoder.admitElements(of: value, below: depth, state: state)
        try beginValue(value)
        try stream.json(value, depth: depth)
    }
    func set(_ value: String) throws {
        if !open { try native().set(.string(value)); return }
        try beginValue(.string(value)); try stream.string(value)
    }
    func set<T: FixedWidthInteger>(integer value: T) throws {
        if !open { try native().set(.number(JSONNumber(integer: value))); return }
        try beginValue(.number(JSONNumber(integer: value))); try stream.integer(value)
    }
    func set(_ value: Double) throws {
        guard open, stream.writesDirectly(value) else { try setExact(value); return }
        try beginValue(try JSONNativeEncoder.floating(value, state: state, path: { self.codingPath })); try stream.floating(value)
    }
    func setExact<T: BinaryFloatingPoint>(_ value: T) throws {
        try set(JSONNativeEncoder.floating(value, state: state, path: { self.codingPath }))
    }
    func encode<T: Encodable>(_ value: T) throws {
        if !open { try native().encode(value); return }
        let type = ObjectIdentifier(T.self)
        if type == ObjectIdentifier(String.self) { try set(JSONSameType.cast(value, to: String.self)); return }
        if type == ObjectIdentifier(Int.self) { try set(integer: JSONSameType.cast(value, to: Int.self)); return }
        if type == ObjectIdentifier(Double.self) { try set(JSONSameType.cast(value, to: Double.self)); return }
        if try JSONStreamArrays.accepts(value, type, in: self) {
            try beginValue(try scalarArrayPayload(value)); try JSONStreamArrays.write(value, type, depth: depth, in: self); return
        }
        if let scalar = try JSONNativeEncoder.scalar(value, depth: depth, state: state, path: { self.codingPath }) { try set(scalar) }
        else { try encodeCaller(value) }
    }
    private func scalarArrayPayload<T: Encodable>(_ value: T) throws -> JSON {
        guard let payload = try JSONNativeEncoder.scalar(value, depth: depth, state: state, path: { self.codingPath }) else {
            throw JSONFailure(.configuration, code: .invalidOperation)
        }
        return payload
    }
    /// Runs the caller's `encode(to:)`; string-keyed dictionaries keep their keys
    /// under a key strategy.
    @inline(__always) private func encodeCaller<T: Encodable>(_ value: T) throws {
        if !state.plainKeys, let dictionary = value as? any JSONVerbatimKeyedEncodable {
            try dictionary.encodeVerbatimKeys(to: self); return
        }
        try value.encode(to: self)
    }
    /// Writes a member or element, whose place `begin` opens once the value is known to
    /// have a JSON form.
    @inline(__always)
    func encodeChild<T: Encodable>(_ value: T, key: () -> JSONEncodingPathKey, begin: () throws -> JSONStreamSlot) throws {
        let type = ObjectIdentifier(T.self)
        if type == ObjectIdentifier(String.self) {
            let slot = try begin(); try stream.string(JSONSameType.cast(value, to: String.self)); try end(slot); return
        }
        if type == ObjectIdentifier(Int.self) {
            let slot = try begin(); try stream.integer(JSONSameType.cast(value, to: Int.self)); try end(slot); return
        }
        if type == ObjectIdentifier(Double.self) {
            try encodeChild(floating: JSONSameType.cast(value, to: Double.self), key: key, begin: begin); return
        }
        if type == ObjectIdentifier(Bool.self) {
            let slot = try begin(); try stream.boolean(JSONSameType.cast(value, to: Bool.self)); try end(slot); return
        }
        // The exact standard-library matrix has no caller-defined child callback.
        // Leave unusual values and inadmissible dimensions to the native tree.
        if type == ObjectIdentifier([[Double]].self) {
            let rows = JSONSameType.cast(value, to: [[Double]].self)
            if try JSONStreamArrays.acceptsMatrix(rows, depth: depth + 1, in: self) {
                let slot = try begin()
                try JSONStreamArrays.writeMatrix(rows, depth: depth + 1, in: self)
                try end(slot); return
            }
        }
        if try JSONStreamArrays.accepts(value, type, in: self) {
            // The tree converts floating-point elements, one level deeper, before it opens their place.
            if type == ObjectIdentifier([Double].self), !JSONSameType.cast(value, to: [Double].self).isEmpty {
                try state.meter.require(.maxDepth, UInt64(depth) + 2)
            }
            let slot = try begin(); try JSONStreamArrays.write(value, type, depth: depth + 1, in: self); try end(slot); return
        }
        if let scalar = try JSONNativeEncoder.scalar(value, depth: depth + 1, state: state, path: { path(appending: key()) }) {
            try encodeChild(json: scalar, begin: begin); return
        }
        try beginChild(key(), in: begin())
        // The child's value ends even when the caller's code throws: a caller that
        // catches the error keeps what was written, as in `JSONNativeEncoder`.
        do { try child!.encodeCaller(value) } catch { try endChild(); throw error }
        try endChild()
    }
    private func beginChild(_ key: JSONEncodingPathKey, in slot: JSONStreamSlot) {
        let next = stream.takeSpare(depth: depth + 1) ?? JSONStreamEncoder(childOf: self)
        next.parent = self; next.pathKey = key; next.phase = .unset; next.open = true
        next.start = stream.output.bytes.count
        self.slot = slot; child = next; open = false
    }
    private func endChild() throws {
        let kept = unsafe !isKnownUniquelyReferenced(&storedChild)
        guard let child else { return }
        self.child = nil
        // Otherwise this encoder became a tree, which already holds the child's.
        if late == nil {
            try child.close(kept: kept)
            open = true
            try end(slot)
        }
        if !kept { child.parent = nil; child.late = nil; stream.keepSpare(child) }
    }
    @inline(__always)
    func encodeChild(floating value: Double, key: () -> JSONEncodingPathKey, begin: () throws -> JSONStreamSlot) throws {
        guard stream.writesDirectly(value) else {
            try encodeChild(json: JSONNativeEncoder.floating(value, state: state, path: { path(appending: key()) }), begin: begin); return
        }
        let slot = try begin(); try stream.floating(value); try end(slot)
    }
    @inline(__always)
    func encodeChild(json value: JSON, begin: () throws -> JSONStreamSlot) throws {
        try JSONNativeEncoder.admitElements(of: value, below: depth + 1, state: state)
        let slot = try begin(); try stream.json(value, depth: depth + 1); try end(slot)
    }
    /// A tree in the place `begin` opens, for a container or encoder that the caller may
    /// fill in any order with others.
    func detachedChild(_ key: JSONEncodingPathKey, begin: () throws -> JSONStreamSlot) -> JSONNativeEncoder {
        let box = JSONEncodingBox()
        state.latch {
            let slot = try begin()
            try stream.detach(box, depth: depth + 1)
            try end(slot)
        }
        return JSONNativeEncoder(detached: box, state: state, path: path(appending: key), depth: depth + 1)
    }
}

/// Arrays of plain scalars, written without a container or per-element dispatch.
private enum JSONStreamArrays {
    /// Whether `write` handles the value; a floating-point element that needs the
    /// coding strategies or an error leaves the whole array to the general path.
    @inline(__always)
    static func accepts<T>(_ value: T, _ type: ObjectIdentifier, in encoder: JSONStreamEncoder) throws -> Bool {
        if type == ObjectIdentifier([String].self) || type == ObjectIdentifier([Int].self) { return true }
        if type == ObjectIdentifier([Double].self) {
            return try acceptsDoubles(JSONSameType.cast(value, to: [Double].self), in: encoder)
        }
        return false
    }
    @inline(__always)
    private static func acceptsDoubles(_ values: [Double], in encoder: JSONStreamEncoder) throws -> Bool {
        let quantum = Int(encoder.state.meter.limits[.cancellationQuantum])
        var start = 0
        while start < values.count {
            let step = min(quantum, values.count - start)
            try encoder.state.meter.work(UInt64(step))
            if !values[start..<start + step].allSatisfy(encoder.stream.writesDirectly) { return false }
            start += step
        }
        return true
    }
    /// Admit only matrices whose shape and node count fit before taking the
    /// short path. In particular, keep the tree's incremental limit errors
    /// and exact nested coding paths for nonfinite values. Every inspected row
    /// (even an empty one) and scalar consumes work on the invocation's meter.
    static func acceptsMatrix(_ rows: [[Double]], depth: Int, in encoder: JSONStreamEncoder) throws -> Bool {
        let limits = encoder.state.meter.limits
        guard UInt64(rows.count) <= limits[.arrayItems],
              rows.isEmpty || UInt64(depth) + 1 <= limits[.maxDepth] else { return false }
        let used = encoder.state.meter.used(.nodes)
        guard used <= limits[.nodes] else { return false }
        let available = limits[.nodes] - used
        var nodes = UInt64(rows.count) + 1
        guard nodes <= available else { return false }
        for row in rows {
            try encoder.state.meter.work()
            guard UInt64(row.count) <= limits[.arrayItems],
                  row.isEmpty || UInt64(depth) + 2 <= limits[.maxDepth],
                  UInt64(row.count) <= available - nodes else { return false }
            nodes += UInt64(row.count)
            guard try acceptsDoubles(row, in: encoder) else { return false }
        }
        return true
    }
    /// Rows are ordinary arrays and use the existing scalar writer with the
    /// same node, numeric, capacity, indentation and cancellation accounting.
    static func writeMatrix(_ rows: [[Double]], depth: Int, in encoder: JSONStreamEncoder) throws {
        let stream = encoder.stream
        try elements(rows, depth, stream) { row in
            try elements(row, depth + 1, stream) { try stream.floating($0) }
        }
    }
    static func write<T>(_ value: T, _ type: ObjectIdentifier, depth: Int, in encoder: JSONStreamEncoder) throws {
        let stream = encoder.stream
        if type == ObjectIdentifier([String].self) {
            try elements(JSONSameType.cast(value, to: [String].self), depth, stream) { try stream.string($0) }
        } else if type == ObjectIdentifier([Int].self) {
            try elements(JSONSameType.cast(value, to: [Int].self), depth, stream) { try stream.integer($0) }
        } else {
            try elements(JSONSameType.cast(value, to: [Double].self), depth, stream) { try stream.floating($0) }
        }
    }
    @inline(__always)
    private static func elements<E>(_ values: [E], _ depth: Int, _ stream: JSONStreamWriter, _ body: (E) throws -> Void) throws {
        try stream.state.meter.work(); try stream.state.meter.charge(.nodes)
        try stream.state.meter.require(.maxDepth, values.isEmpty ? 1 : UInt64(depth) + 1)
        try stream.state.meter.require(.arrayItems, UInt64(values.count))
        try stream.output.reserveScratch(1, meter: &stream.state.meter)
        stream.output.bytes.append(91)
        var first = true
        for value in values {
            if first { first = false } else {
                try stream.output.reserveScratch(1, meter: &stream.state.meter)
                stream.output.bytes.append(44)
            }
            try stream.output.newline(depth + 1, meter: &stream.state.meter)
            try body(value)
        }
        if !first { try stream.output.newline(depth, meter: &stream.state.meter) }
        try stream.output.reserveScratch(1, meter: &stream.state.meter)
        stream.output.bytes.append(93)
        try stream.output.flushIfNeeded(meter: &stream.state.meter)
    }
}

struct JSONStreamKeyedContainer<Key: CodingKey>: KeyedEncodingContainerProtocol {
    let encoder: JSONStreamEncoder
    var codingPath: [any CodingKey] { encoder.codingPath }
    @inline(__always) private func begin(_ key: Key) throws -> JSONStreamSlot {
        try encoder.beginMember(encoder.state.plainKeys ? key.stringValue : encoder.state.jsonName(key))
    }
    private func native() throws -> JSONKeyedEncodingContainer<Key> { .init(encoder: try encoder.native()) }
    @inline(__always) private func integer<T: FixedWidthInteger & Encodable>(_ value: T, _ key: Key) throws {
        if !encoder.open { var tree = try native(); try tree.encode(value, forKey: key); return }
        let slot = try begin(key); try encoder.stream.integer(value); try encoder.end(slot)
    }
    mutating func encodeNil(forKey key: Key) throws {
        if !encoder.open { var tree = try native(); try tree.encodeNil(forKey: key); return }
        let slot = try begin(key); try encoder.stream.null(); try encoder.end(slot)
    }
    mutating func encode(_ value: Bool, forKey key: Key) throws {
        if !encoder.open { var tree = try native(); try tree.encode(value, forKey: key); return }
        let slot = try begin(key); try encoder.stream.boolean(value); try encoder.end(slot)
    }
    mutating func encode(_ value: String, forKey key: Key) throws {
        if !encoder.open { var tree = try native(); try tree.encode(value, forKey: key); return }
        let slot = try begin(key); try encoder.stream.string(value); try encoder.end(slot)
    }
    mutating func encode(_ value: Double, forKey key: Key) throws {
        if !encoder.open { var tree = try native(); try tree.encode(value, forKey: key); return }
        try encoder.encodeChild(floating: value, key: { .key(key) }, begin: { try begin(key) })
    }
    mutating func encode(_ value: Float, forKey key: Key) throws {
        if !encoder.open { var tree = try native(); try tree.encode(value, forKey: key); return }
        try encoder.encodeChild(json: JSONNativeEncoder.floating(value, state: encoder.state, path: { encoder.path(appending: .key(key)) }),
                                begin: { try begin(key) })
    }
    mutating func encode(_ value: Int, forKey key: Key) throws { try integer(value, key) }
    mutating func encode(_ value: Int8, forKey key: Key) throws { try integer(value, key) }
    mutating func encode(_ value: Int16, forKey key: Key) throws { try integer(value, key) }
    mutating func encode(_ value: Int32, forKey key: Key) throws { try integer(value, key) }
    mutating func encode(_ value: Int64, forKey key: Key) throws { try integer(value, key) }
    mutating func encode(_ value: UInt, forKey key: Key) throws { try integer(value, key) }
    mutating func encode(_ value: UInt8, forKey key: Key) throws { try integer(value, key) }
    mutating func encode(_ value: UInt16, forKey key: Key) throws { try integer(value, key) }
    mutating func encode(_ value: UInt32, forKey key: Key) throws { try integer(value, key) }
    mutating func encode(_ value: UInt64, forKey key: Key) throws { try integer(value, key) }
    mutating func encode<T: Encodable>(_ value: T, forKey key: Key) throws {
        if !encoder.open { var tree = try native(); try tree.encode(value, forKey: key); return }
        try encoder.encodeChild(value, key: { .key(key) }, begin: { try begin(key) })
    }
    mutating func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type, forKey key: Key) -> KeyedEncodingContainer<NestedKey> {
        if !encoder.open { var tree = JSONKeyedEncodingContainer<Key>(encoder: encoder.latchedNative()); return tree.nestedContainer(keyedBy: type, forKey: key) }
        return encoder.detachedChild(.key(key), begin: { try begin(key) }).container(keyedBy: type)
    }
    mutating func nestedUnkeyedContainer(forKey key: Key) -> any UnkeyedEncodingContainer {
        if !encoder.open { var tree = JSONKeyedEncodingContainer<Key>(encoder: encoder.latchedNative()); return tree.nestedUnkeyedContainer(forKey: key) }
        return encoder.detachedChild(.key(key), begin: { try begin(key) }).unkeyedContainer()
    }
    mutating func superEncoder() -> any Encoder {
        if !encoder.open { var tree = JSONKeyedEncodingContainer<Key>(encoder: encoder.latchedNative()); return tree.superEncoder() }
        let key = JSONCodingKey("super")
        return encoder.detachedChild(.key(key), begin: { try encoder.beginMember(encoder.state.jsonName(key)) })
    }
    mutating func superEncoder(forKey key: Key) -> any Encoder {
        if !encoder.open { var tree = JSONKeyedEncodingContainer<Key>(encoder: encoder.latchedNative()); return tree.superEncoder(forKey: key) }
        return encoder.detachedChild(.key(key), begin: { try begin(key) })
    }
}

struct JSONStreamUnkeyedContainer: UnkeyedEncodingContainer {
    let encoder: JSONStreamEncoder
    var codingPath: [any CodingKey] { encoder.codingPath }
    var count: Int { encoder.elementCount }
    private func native() throws -> any UnkeyedEncodingContainer { try encoder.native().unkeyedContainer() }
    @inline(__always) private func integer<T: FixedWidthInteger & Encodable>(_ value: T) throws {
        if !encoder.open { var tree = try native(); try tree.encode(value); return }
        let slot = try encoder.beginElement(); try encoder.stream.integer(value); try encoder.end(slot)
    }
    mutating func encodeNil() throws {
        if !encoder.open { var tree = try native(); try tree.encodeNil(); return }
        _ = try encoder.beginElement(); try encoder.stream.null()
    }
    mutating func encode(_ value: Bool) throws {
        if !encoder.open { var tree = try native(); try tree.encode(value); return }
        _ = try encoder.beginElement(); try encoder.stream.boolean(value)
    }
    mutating func encode(_ value: String) throws {
        if !encoder.open { var tree = try native(); try tree.encode(value); return }
        _ = try encoder.beginElement(); try encoder.stream.string(value)
    }
    mutating func encode(_ value: Double) throws {
        if !encoder.open { var tree = try native(); try tree.encode(value); return }
        let index = count
        try encoder.encodeChild(floating: value, key: { .index(index) }, begin: { try encoder.beginElement() })
    }
    mutating func encode(_ value: Float) throws {
        if !encoder.open { var tree = try native(); try tree.encode(value); return }
        let index = count
        try encoder.encodeChild(json: JSONNativeEncoder.floating(value, state: encoder.state, path: { encoder.path(appending: .index(index)) }),
                                begin: { try encoder.beginElement() })
    }
    mutating func encode(_ value: Int) throws { try integer(value) }
    mutating func encode(_ value: Int8) throws { try integer(value) }
    mutating func encode(_ value: Int16) throws { try integer(value) }
    mutating func encode(_ value: Int32) throws { try integer(value) }
    mutating func encode(_ value: Int64) throws { try integer(value) }
    mutating func encode(_ value: UInt) throws { try integer(value) }
    mutating func encode(_ value: UInt8) throws { try integer(value) }
    mutating func encode(_ value: UInt16) throws { try integer(value) }
    mutating func encode(_ value: UInt32) throws { try integer(value) }
    mutating func encode(_ value: UInt64) throws { try integer(value) }
    mutating func encode<T: Encodable>(_ value: T) throws {
        if !encoder.open { var tree = try native(); try tree.encode(value); return }
        let index = count
        try encoder.encodeChild(value, key: { .index(index) }, begin: { try encoder.beginElement() })
    }
    private func detached() -> JSONNativeEncoder { encoder.detachedChild(.index(count), begin: { try encoder.beginElement() }) }
    mutating func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type) -> KeyedEncodingContainer<NestedKey> {
        if !encoder.open { var tree = encoder.latchedNative().unkeyedContainer(); return tree.nestedContainer(keyedBy: type) }
        return detached().container(keyedBy: type)
    }
    mutating func nestedUnkeyedContainer() -> any UnkeyedEncodingContainer {
        if !encoder.open { var tree = encoder.latchedNative().unkeyedContainer(); return tree.nestedUnkeyedContainer() }
        return detached().unkeyedContainer()
    }
    mutating func superEncoder() -> any Encoder {
        if !encoder.open { var tree = encoder.latchedNative().unkeyedContainer(); return tree.superEncoder() }
        return detached()
    }
}

struct JSONStreamSingleContainer: SingleValueEncodingContainer {
    let encoder: JSONStreamEncoder
    var codingPath: [any CodingKey] { encoder.codingPath }
    mutating func encodeNil() throws { try encoder.set(.null) }
    mutating func encode<T: Encodable>(_ value: T) throws { try encoder.encode(value) }
    mutating func encode(_ value: Bool) throws { try encoder.set(.boolean(value)) }
    mutating func encode(_ value: String) throws { try encoder.set(value) }
    mutating func encode(_ value: Double) throws { try encoder.set(value) }
    mutating func encode(_ value: Float) throws { try encoder.setExact(value) }
    mutating func encode(_ value: Int) throws { try encoder.set(integer: value) }
    mutating func encode(_ value: Int8) throws { try encoder.set(integer: value) }
    mutating func encode(_ value: Int16) throws { try encoder.set(integer: value) }
    mutating func encode(_ value: Int32) throws { try encoder.set(integer: value) }
    mutating func encode(_ value: Int64) throws { try encoder.set(integer: value) }
    mutating func encode(_ value: UInt) throws { try encoder.set(integer: value) }
    mutating func encode(_ value: UInt8) throws { try encoder.set(integer: value) }
    mutating func encode(_ value: UInt16) throws { try encoder.set(integer: value) }
    mutating func encode(_ value: UInt32) throws { try encoder.set(integer: value) }
    mutating func encode(_ value: UInt64) throws { try encoder.set(integer: value) }
}
