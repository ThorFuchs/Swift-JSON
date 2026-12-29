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
/// The bytes, coding errors and ceilings are those of `JSONNativeEncoder` followed by
/// `JSONBufferWriter`. No value is kept, so fewer retained bytes and work units are charged.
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
    /// Finished encoders kept for reuse, one per depth. They point to their parents and
    /// this writer, so `encode` drops them at the end.
    @exclusivity(unchecked) private var storedSpares: [JSONStreamEncoder?] = []
    private var spares: [JSONStreamEncoder?] {
        _read { yield unsafe storedSpares }
        _modify { yield unsafe &storedSpares }
    }

    private init(options: JSONWritingOptions, state: JSONCodingState) {
        self.state = state
        sortsKeys = options.keyOrder == .scalar
        keySeparatorSize = options.indentation == nil ? 1 : 2
        seed = UInt64.random(in: .min ... .max)
        let limits = state.meter.limits
        admitsMachineNumbers = limits[.numberDigits] >= 20 && limits[.absoluteExponent] >= 400
        unsafe storedOutput = JSONBufferWriter(options: options, countsOutput: false)
        // Small documents then grow neither buffer.
        output.bytes.reserveCapacity(480)
        members.reserveCapacity(16)
    }

    static func encode<T: Encodable>(_ value: T, options: JSONWritingOptions, state: JSONCodingState) throws -> [UInt8] {
        if let indentation = options.indentation, !(0...8).contains(indentation) { throw JSONFailure(.configuration, code: .invalidLimits) }
        try state.check()
        let stream = JSONStreamWriter(options: options, state: state)
        defer { stream.spares = [] }
        let root = JSONStreamEncoder(stream: stream)
        try root.encode(value)
        try root.close()
        try state.check()
        return try stream.finish()
    }
    private func finish() throws -> [UInt8] {
        var output = JSONBufferWriter(options: output.options, countsOutput: false)
        swap(&output, &self.output)
        return try output.finish(detached: detached, meter: &state.meter)
    }

    func takeSpare(depth: Int, parent: JSONStreamEncoder) -> JSONStreamEncoder? {
        guard depth < spares.count, let spare = spares[depth], spare.parent === parent else { return nil }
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
        JSONDetachedEncoding.appendPlaceholder(detached.count, to: &output.bytes)
        detached.append(.init(box: box, depth: depth))
    }
    func null() throws {
        try scalar()
        output.bytes.append(110); output.bytes.append(117); output.bytes.append(108); output.bytes.append(108)
    }
    func boolean(_ value: Bool) throws {
        try scalar()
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
        let start = output.bytes.count
        if value < 0 { output.bytes.append(45) }
        JSONASCIIDigits(magnitude).append(to: &output.bytes)
        try finishNumber(from: start)
    }
    /// Writes a number that `writesDirectly` accepts.
    func floating(_ value: Double) throws {
        // Subnormal numbers have no inline shortest digits; they take the exact path.
        guard let small = SmallDecimal(shortest: value) else {
            try json(JSONNativeEncoder.floating(value, state: state, path: { [] }), depth: 0); return
        }
        try scalar()
        let start = output.bytes.count
        JSONNumber(small: small).appendNormalized(to: &output.bytes)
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

/// The encoder `JSONWriter.encode` hands to `encode(to:)`. It writes in call order; at
/// any time only the innermost encoder is open. An encoder whose `encode(to:)` wrote
/// nothing still takes its value later. A caller that adds to a finished value, or to an
/// outer container while an inner value encodes, gets an error.
package final class JSONStreamEncoder: Encoder {
    enum Phase { case unset, value, object, array }
    let stream: JSONStreamWriter
    package let state: JSONCodingState
    let depth: Int
    let parent: JSONStreamEncoder?
    // Changed only by the synchronous calls of one invocation, as in `JSONNativeEncoder`.
    @exclusivity(unchecked) private var storedPathKey: JSONEncodingPathKey = .root
    @exclusivity(unchecked) private var storedPhase = Phase.unset
    @exclusivity(unchecked) private var storedCount = 0
    @exclusivity(unchecked) private var storedBase = 0
    @exclusivity(unchecked) private var storedOpen = true
    @exclusivity(unchecked) private var storedLate: JSONNativeEncoder?
    @exclusivity(unchecked) private var storedTable: [Int32] = []
    /// The tree that takes a value after `encode(to:)` returned without one.
    private var late: JSONNativeEncoder? { get { unsafe storedLate } set { unsafe storedLate = newValue } }
    private var pathKey: JSONEncodingPathKey { get { unsafe storedPathKey } set { unsafe storedPathKey = newValue } }
    private var phase: Phase { get { unsafe storedPhase } set { unsafe storedPhase = newValue } }
    /// Members or elements so far.
    private(set) var count: Int { get { unsafe storedCount } set { unsafe storedCount = newValue } }
    /// The first of this object's members in `stream.members`.
    private var base: Int { get { unsafe storedBase } set { unsafe storedBase = newValue } }
    /// False while a child encodes and after this encoder's value ended.
    private var open: Bool { get { unsafe storedOpen } set { unsafe storedOpen = newValue } }
    /// Open-addressing slots with member positions, for objects of more than `linearMembers`.
    private var table: [Int32] {
        _read { yield unsafe storedTable }
        _modify { yield unsafe &storedTable }
    }
    private static let linearMembers = 16

    init(stream: JSONStreamWriter) { self.stream = stream; state = stream.state; depth = 0; parent = nil }
    private init(parent: JSONStreamEncoder) {
        stream = parent.stream; state = parent.state; depth = parent.depth + 1; self.parent = parent
    }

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
    /// An encoder used while a child encodes, or after its value ended, has no place
    /// left in the document. The failure ends the operation even if the caller catches it.
    @inline(never) private func misuse() throws {
        let failure = EncodingError.invalidValue("encoder", .init(codingPath: codingPath,
            debugDescription: "Encoder used outside its encode(to:) call"))
        state.latch { throw failure }
        throw failure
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
            stream.output.bytes.append(requested == .object ? 123 : 91)
        }
    }
    package func container<Key: CodingKey>(keyedBy type: Key.Type) -> KeyedEncodingContainer<Key> {
        if let late { return late.container(keyedBy: type) }
        begin(.object)
        return KeyedEncodingContainer(JSONStreamKeyedContainer<Key>(encoder: self))
    }
    package func unkeyedContainer() -> any UnkeyedEncodingContainer {
        if let late { return late.unkeyedContainer() }
        begin(.array)
        return JSONStreamUnkeyedContainer(encoder: self)
    }
    package func singleValueContainer() -> any SingleValueEncodingContainer {
        if let late { return late.singleValueContainer() }
        return JSONStreamSingleContainer(encoder: self)
    }

    /// Ends this encoder's value. A value that never came fails when the document is
    /// finished, unless a later member with the same key replaces it.
    func close() throws {
        defer { open = false }
        switch phase {
        case .value: return
        case .unset:
            let box = JSONEncodingBox()
            late = JSONNativeEncoder(detached: box, state: state, path: codingPath, depth: depth)
            try stream.detach(box, depth: depth); return
        case .array:
            if count > 0 { try stream.output.newline(depth) }
            stream.output.bytes.append(93)
        case .object:
            if count > 0 {
                if stream.sortsKeys, count > 1 { try sortMembers() }
                stream.members.removeLast(count)
                if stream.sortsKeys { stream.names.removeLast(count) }
                try state.meter.release(UInt64(count) * JSONLogicalWeights.member)
                try stream.output.newline(depth)
            }
            stream.output.bytes.append(125)
        }
        try state.meter.release(JSONLogicalWeights.frame)
        try stream.output.flushIfNeeded(meter: &state.meter)
    }
    /// Reorders the members by unsigned UTF-8 key order, the writer's scalar key order.
    private func sortMembers() throws {
        let range = base..<base + count
        let sortedAlready = zip(range, range.dropFirst()).allSatisfy {
            stream.names[$0].utf8.lexicographicallyPrecedes(stream.names[$1].utf8)
        }
        try state.meter.work(UInt64(count))
        if sortedAlready { return }
        let regionStart = stream.members[base].start, end = stream.output.bytes.count
        let members = UInt64(count), scratch = members * JSONLogicalWeights.member + UInt64(end - regionStart)
        try state.meter.retain(scratch)
        try state.meter.work(members * UInt64(max(1, UInt64.bitWidth - members.leadingZeroBitCount)) + JSONBufferWriter.moveWork(end - regionStart))
        let order = range.sorted { stream.names[$0].utf8.lexicographicallyPrecedes(stream.names[$1].utf8) }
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
        if position > 0 { stream.output.bytes.append(44) }
        try stream.output.newline(depth + 1)
        let start = stream.output.bytes.count
        try stream.output.quoted(name, meter: &state.meter)
        let end = stream.output.bytes.count
        let fingerprint = JSONSWAR.fingerprint(stream.output.bytes, from: start, to: end, seed: stream.seed)
        if let earlier = try find(fingerprint, start, end) {
            stream.output.bytes.removeLast(end - mark); stream.output.didRemove()
            return .init(replaced: earlier, start: mark)
        }
        try state.meter.require(.objectMembers, UInt64(position) + 1)
        try state.meter.retain(JSONLogicalWeights.member)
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
        try state.meter.work(UInt64(end - start))
        let output = stream.output.bytes
        return output[member.start..<member.start + (end - start)].elementsEqual(output[start..<end])
    }
    /// Adds a member that `find` reported absent to the table, which stays at most half full.
    private func index(_ fingerprint: UInt64, position: Int) throws {
        if position == Self.linearMembers || (position + 1) * 2 > table.count {
            guard position < Int(Int32.max) / 4 else { throw JSONFailure(.resource, code: .counterOverflow) }
            let size = position == Self.linearMembers ? 64 : table.count * 2
            if size > table.count { try state.meter.retain(UInt64(size - table.count) * 4) }
            try state.meter.work(UInt64(size))
            table.removeAll(keepingCapacity: true)
            table.append(contentsOf: repeatElement(-1, count: size))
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
        if position > 0 { stream.output.bytes.append(44) }
        try stream.output.newline(depth + 1)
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
        let value = Array(stream.output.bytes[slot.start...])
        try state.meter.work(JSONBufferWriter.moveWork(stream.output.bytes.count - from))
        stream.output.bytes.removeLast(value.count)
        stream.output.bytes.replaceSubrange(from..<to, with: value)
        stream.output.didRemove()
        let shift = value.count - (to - from)
        if member < last {
            for later in (member + 1)...last { stream.members[later].start += shift; stream.members[later].value += shift }
        }
    }

    // MARK: Values

    /// Stores this encoder's one value; throws without writing when it already has one.
    private func beginValue(_ value: Any) throws {
        try admitUse()
        guard phase == .unset else {
            throw EncodingError.invalidValue(value, .init(codingPath: codingPath, debugDescription: "Value encoded twice"))
        }
        phase = .value
    }
    package func set(_ value: JSON) throws {
        if let late { try late.set(value); return }
        try state.check(); try JSONNativeEncoder.admitElements(of: value, below: depth, state: state)
        try beginValue(value)
        try stream.json(value, depth: depth)
    }
    func set(_ value: String) throws {
        if late != nil { try set(.string(value)); return }
        try beginValue(value); try stream.string(value)
    }
    func set<T: FixedWidthInteger>(integer value: T) throws {
        if late != nil { try set(.number(JSONNumber(integer: value))); return }
        try beginValue(value); try stream.integer(value)
    }
    func set(_ value: Double) throws {
        guard late == nil, stream.writesDirectly(value) else { try setExact(value); return }
        try beginValue(value); try stream.floating(value)
    }
    func setExact<T: BinaryFloatingPoint>(_ value: T) throws {
        try set(JSONNativeEncoder.floating(value, state: state, path: { self.codingPath }))
    }
    func encode<T: Encodable>(_ value: T) throws {
        if let late { try late.encode(value); return }
        let type = ObjectIdentifier(T.self)
        if type == ObjectIdentifier(String.self) { try set(JSONSameType.cast(value, to: String.self)); return }
        if type == ObjectIdentifier(Int.self) { try set(integer: JSONSameType.cast(value, to: Int.self)); return }
        if type == ObjectIdentifier(Double.self) { try set(JSONSameType.cast(value, to: Double.self)); return }
        if try JSONStreamArrays.accepts(value, type, in: self) {
            try beginValue(value); try JSONStreamArrays.write(value, type, depth: depth, in: self); return
        }
        if let scalar = try JSONNativeEncoder.scalar(value, depth: depth, state: state, path: { self.codingPath }) { try set(scalar) }
        else { try encodeCaller(value) }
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
        if try JSONStreamArrays.accepts(value, type, in: self) {
            let slot = try begin(); try JSONStreamArrays.write(value, type, depth: depth + 1, in: self); try end(slot); return
        }
        if let scalar = try JSONNativeEncoder.scalar(value, depth: depth + 1, state: state, path: { path(appending: key()) }) {
            try encodeChild(json: scalar, begin: begin); return
        }
        let slot = try begin()
        var child = child(key())
        open = false
        // The child's value ends even when the caller's code throws: a caller that
        // catches the error keeps what was written, as in `JSONNativeEncoder`.
        do { try child.encodeCaller(value) }
        catch {
            try child.close(); open = true
            try end(slot)
            throw error
        }
        try child.close(); open = true
        try end(slot)
        if isKnownUniquelyReferenced(&child) { stream.keepSpare(child) }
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
    private func child(_ key: JSONEncodingPathKey) -> JSONStreamEncoder {
        let child = stream.takeSpare(depth: depth + 1, parent: self) ?? JSONStreamEncoder(parent: self)
        child.pathKey = key; child.phase = .unset; child.open = true; child.late = nil
        return child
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
            return JSONSameType.cast(value, to: [Double].self).allSatisfy(encoder.stream.writesDirectly)
        }
        return false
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
        try stream.state.meter.require(.arrayItems, UInt64(values.count))
        if !values.isEmpty { try stream.state.meter.require(.maxDepth, UInt64(depth) + 1) }
        stream.output.bytes.append(91)
        var first = true
        for value in values {
            if first { first = false } else { stream.output.bytes.append(44) }
            try stream.output.newline(depth + 1)
            try body(value)
        }
        if !first { try stream.output.newline(depth) }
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
    @inline(__always) private func integer<T: FixedWidthInteger>(_ value: T, _ key: Key) throws {
        let slot = try begin(key); try encoder.stream.integer(value); try encoder.end(slot)
    }
    mutating func encodeNil(forKey key: Key) throws { let slot = try begin(key); try encoder.stream.null(); try encoder.end(slot) }
    mutating func encode(_ value: Bool, forKey key: Key) throws {
        let slot = try begin(key); try encoder.stream.boolean(value); try encoder.end(slot)
    }
    mutating func encode(_ value: String, forKey key: Key) throws {
        let slot = try begin(key); try encoder.stream.string(value); try encoder.end(slot)
    }
    mutating func encode(_ value: Double, forKey key: Key) throws {
        try encoder.encodeChild(floating: value, key: { .key(key) }, begin: { try begin(key) })
    }
    mutating func encode(_ value: Float, forKey key: Key) throws {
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
        try encoder.encodeChild(value, key: { .key(key) }, begin: { try begin(key) })
    }
    mutating func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type, forKey key: Key) -> KeyedEncodingContainer<NestedKey> {
        encoder.detachedChild(.key(key), begin: { try begin(key) }).container(keyedBy: type)
    }
    mutating func nestedUnkeyedContainer(forKey key: Key) -> any UnkeyedEncodingContainer {
        encoder.detachedChild(.key(key), begin: { try begin(key) }).unkeyedContainer()
    }
    mutating func superEncoder() -> any Encoder {
        let key = JSONCodingKey("super")
        return encoder.detachedChild(.key(key), begin: { try encoder.beginMember(encoder.state.jsonName(key)) })
    }
    mutating func superEncoder(forKey key: Key) -> any Encoder { encoder.detachedChild(.key(key), begin: { try begin(key) }) }
}

struct JSONStreamUnkeyedContainer: UnkeyedEncodingContainer {
    let encoder: JSONStreamEncoder
    var codingPath: [any CodingKey] { encoder.codingPath }
    var count: Int { encoder.count }
    @inline(__always) private func integer<T: FixedWidthInteger>(_ value: T) throws {
        let slot = try encoder.beginElement(); try encoder.stream.integer(value); try encoder.end(slot)
    }
    mutating func encodeNil() throws { _ = try encoder.beginElement(); try encoder.stream.null() }
    mutating func encode(_ value: Bool) throws { _ = try encoder.beginElement(); try encoder.stream.boolean(value) }
    mutating func encode(_ value: String) throws { _ = try encoder.beginElement(); try encoder.stream.string(value) }
    mutating func encode(_ value: Double) throws {
        let index = count
        try encoder.encodeChild(floating: value, key: { .index(index) }, begin: { try encoder.beginElement() })
    }
    mutating func encode(_ value: Float) throws {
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
        let index = count
        try encoder.encodeChild(value, key: { .index(index) }, begin: { try encoder.beginElement() })
    }
    private func detached() -> JSONNativeEncoder { encoder.detachedChild(.index(count), begin: { try encoder.beginElement() }) }
    mutating func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type) -> KeyedEncodingContainer<NestedKey> {
        detached().container(keyedBy: type)
    }
    mutating func nestedUnkeyedContainer() -> any UnkeyedEncodingContainer { detached().unkeyedContainer() }
    mutating func superEncoder() -> any Encoder { detached() }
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
