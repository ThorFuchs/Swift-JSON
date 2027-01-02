// SPDX-License-Identifier: Apache-2.0
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
/// An immutable native Codable encoder that produces exact JSON values.
///
/// JSON, JSONObject and JSONNumber bypass lossy foreign serialization. Arbitrary
/// `Encodable` callbacks execute synchronously and their errors propagate.
public struct JSONValueEncoder: Sendable {
    /// The immutable configuration used to create each invocation.
    public let options: JSONCodingOptions
    /// Creates an immutable native encoder facade with invocation-owned mutable state.
    ///
    /// - Parameters:
    ///   - options: The value configuration used by this facade or operation.
    public init(options: JSONCodingOptions = .init()) { self.options = options }
    /// Encodes a Codable value using native exact JSON coding.
    ///
    /// Caller callback errors propagate; encoding and any composed writing share work.
    /// - Returns: The encoded value or UTF-8 bytes, as declared by this overload.
    /// - Throws: Coding, conversion, resource or configuration errors, or cancellation.
    ///
    /// - Parameters:
    ///   - value: The Encodable model; caller encode callbacks propagate their own errors.
    public func encode<T: Encodable>(_ value: T) throws -> JSON { try encodeReport(value).result }
    /// Encodes a Codable value with successful native operation accounting.
    ///
    /// - Returns: An exact JSON value and charged library work. Caller callback work is outside the quota.
    /// - Throws: Coding or caller errors, resource failure, or cancellation.
    ///
    /// - Parameters:
    ///   - value: The Encodable model; caller encode callbacks propagate their own errors.
    ///   - statistics: Receives the charged counts when the operation succeeds; unchanged on failure.
    public func encode<T: Encodable>(_ value: T, statistics: inout JSONOperationStatistics) throws -> JSON {
        let report = try encodeReport(value)
        statistics = report.statistics
        return report.result
    }
    /// Encodes a Codable value with successful native operation accounting.
    ///
    /// - Returns: An exact JSON value and charged library work. Caller callback work is outside the quota.
    /// - Throws: Coding or caller errors, resource failure, or cancellation.
    ///
    /// - Parameters:
    ///   - value: The Encodable model; caller encode callbacks propagate their own errors.
    package func encodeReport<T: Encodable>(_ value: T) throws -> JSONOperationReport<JSON> {
        let meter = try JSONWorkMeter(limits: options.limits, domain: .coding)
        let state = JSONCodingState(options: options, meter: meter)
        let value = try Self.encode(value, state: state)
        return .init(result: value, statistics: state.meter.statistics())
    }
    package static func encode<T: Encodable>(_ value: T, state: JSONCodingState) throws -> JSON {
        let box = try encodeBox(value, state: state)
        let result = try box.materialize(state: state)
        try JSONAdmission.value(result, meter: &state.meter)
        return result
    }
    /// Runs the caller's `encode(to:)` into the encoder's own tree, without building `JSON`.
    package static func encodeBox<T: Encodable>(_ value: T, state: JSONCodingState) throws -> JSONEncodingBox {
        try state.check()
        let box = JSONEncodingBox()
        try state.meter.retain(JSONLogicalWeights.node)
        let encoder = JSONNativeEncoder(box: box, state: state)
        defer { state.releaseSpareEncoders() }
        try encoder.encode(value)
        try state.check()
        return box
    }
}
/// A finished standard-library array whose elements require no caller callback
/// or throwing conversion. Keep its original storage in the native tree and
/// make JSON scalars only when admission, materialization or writing needs them.
package enum JSONEncodingScalarArray {
    case strings([String])
    case booleans([Bool])

    init?<T: Encodable>(_ value: T) {
        let type = ObjectIdentifier(T.self)
        if type == ObjectIdentifier([String].self) { self = .strings(JSONSameType.cast(value, to: [String].self)) }
        else if type == ObjectIdentifier([Bool].self) { self = .booleans(JSONSameType.cast(value, to: [Bool].self)) }
        else { return nil }
    }
    package var count: Int {
        switch self {
        case .strings(let values): values.count
        case .booleans(let values): values.count
        }
    }
    package subscript(index: Int) -> JSON {
        switch self {
        case .strings(let values): .string(values[index])
        case .booleans(let values): .boolean(values[index])
        }
    }
    /// The public value-tree API still returns ordinary JSON arrays.
    func materialize(meter: inout JSONWorkMeter) throws -> JSON {
        var values: [JSON] = []
        values.reserveCapacity(count)
        let quantum = Int(meter.limits[.cancellationQuantum])
        for index in 0..<count {
            if index % quantum == 0 { try meter.checkpoint() }
            values.append(self[index])
        }
        return .array(values)
    }
}
/// One encoded child: a finished value, or a box that nested containers still fill.
/// Scalars are stored as values, so they need no encoder or box of their own.
package enum JSONEncodingSlot {
    case value(JSON)
    case scalars(JSONEncodingScalarArray)
    case box(JSONEncodingBox)
}
/// Physical storage for a native object's ordered members. Small objects use
/// four inline slots; only excess members need an array. This does not change
/// the logical capacity, index probes, or their charges in JSONEncodingBox.
package struct JSONEncodingMembers: RandomAccessCollection {
    package typealias Element = (JSONKey, JSONEncodingSlot)
    package typealias Index = Int
    private var slot0: Element?
    private var slot1: Element?
    private var slot2: Element?
    private var slot3: Element?
    private var overflow: [Element] = []
    package private(set) var count = 0

    package var startIndex: Int { 0 }
    package var endIndex: Int { count }
    package func index(after i: Int) -> Int { i + 1 }
    package func index(before i: Int) -> Int { i - 1 }
    package var capacity: Int { 4 + overflow.capacity }

    package subscript(position: Int) -> Element {
        get {
            precondition(position >= 0 && position < count)
            switch position {
            case 0: return slot0!
            case 1: return slot1!
            case 2: return slot2!
            case 3: return slot3!
            default: return overflow[position - 4]
            }
        }
        set {
            precondition(position >= 0 && position < count)
            switch position {
            case 0: slot0 = newValue
            case 1: slot1 = newValue
            case 2: slot2 = newValue
            case 3: slot3 = newValue
            default: overflow[position - 4] = newValue
            }
        }
    }

    package mutating func reserveCapacity(_ minimumCapacity: Int) {
        if minimumCapacity > 4 { overflow.reserveCapacity(minimumCapacity - 4) }
    }
    package mutating func append(_ member: Element) {
        // Initialize inline slots only once, in insertion order. A replacement
        // uses the subscript and never changes the position or count.
        switch count {
        case 0: slot0 = member
        case 1: slot1 = member
        case 2: slot2 = member
        case 3: slot3 = member
        default: overflow.append(member)
        }
        count += 1
    }
}
/// One node of the encoder's tree. Like `JSONCodingState`, encoder trees are
/// invocation-confined and every access is a short synchronous borrow, so the
/// stored properties of the tree skip dynamic exclusivity tracking; each unchecked
/// declaration has one accessor.
package final class JSONEncodingBox {
    package enum Storage { case unset, value(JSON), keyed, unkeyed([JSONEncodingSlot]) }
    @exclusivity(unchecked) private var storedStorage: Storage = .unset
    package var storage: Storage {
        _read { yield unsafe storedStorage }
        _modify { yield unsafe &storedStorage }
    }
    // Keyed storage lives on the same identity as the box. Acquiring another
    // keyed container does not allocate or copy a second mutable object.
    @exclusivity(unchecked) private var storedMembers = JSONEncodingMembers()
    package private(set) var members: JSONEncodingMembers {
        _read { yield unsafe storedMembers }
        _modify { yield unsafe &storedMembers }
    }
    @exclusivity(unchecked) private var storedIndex = JSONExactKeyIndex()
    private var index: JSONExactKeyIndex {
        _read { yield unsafe storedIndex }
        _modify { yield unsafe &storedIndex }
    }
    @exclusivity(unchecked) private var storedCapacity = 0
    private var capacity: Int {
        get { unsafe storedCapacity }
        set { unsafe storedCapacity = newValue }
    }
    package func setKeyedMember(_ key: JSONKey, slot: JSONEncodingSlot, meter: inout JSONWorkMeter) throws {
        guard case .keyed = storage else { throw JSONFailure(.configuration, code: .invalidOperation) }
        if let position = try index.findBorrowingLinear(key, keyAt: { self.members[$0].0 }, meter: &meter) {
            try meter.work(); members[position] = (key, slot); return
        }
        try meter.require(.objectMembers, UInt64(members.count) + 1)
        if members.count == capacity {
            let (doubled, overflow) = capacity.multipliedReportingOverflow(by: 2)
            guard !overflow else { throw JSONFailure(.resource, code: .counterOverflow) }
            let next = min(Int(meter.limits[.objectMembers]), max(1, doubled))
            let (bytes, byteOverflow) = UInt64(next).multipliedReportingOverflow(by: JSONLogicalWeights.member)
            guard !byteOverflow else { throw JSONFailure(.resource, code: .counterOverflow) }
            try meter.retain(bytes)
            do { try meter.work(UInt64(members.count) + 1) }
            catch { try meter.release(bytes); throw error }
            // Keep the original logical doubling and charge order. The first
            // four physical slots are inline; reserve only excess capacity.
            if members.capacity < next { members.reserveCapacity(next) }
            try meter.release(UInt64(capacity) * JSONLogicalWeights.member)
            capacity = next
        }
        try index.insertAbsentBorrowingLinear(key, position: members.count, keyAt: { self.members[$0].0 }, meter: &meter)
        members.append((key, slot))
    }
    /// The element count of unkeyed storage, or nil for any other storage.
    package var unkeyedCount: Int? {
        if case .unkeyed(let slots) = storage { return slots.count }
        return nil
    }
    /// Appends to unkeyed storage in place. The array is moved out of the enum while
    /// it grows, so it stays uniquely referenced and appending never copies it.
    package func append(_ slot: JSONEncodingSlot) {
        guard case .unkeyed(var slots) = storage else { preconditionFailure("append needs unkeyed storage") }
        storage = .unset
        if slots.capacity == 0 { slots.reserveCapacity(4) }
        slots.append(slot)
        storage = .unkeyed(slots)
    }
    package func materialize(state: JSONCodingState) throws -> JSON {
        enum Step { case slot(JSONEncodingSlot), object([JSONKey]), array(Int) }
        var pending: [Step] = [.slot(.box(self))], results: [JSON] = []
        while let step = pending.popLast() {
            try state.meter.work()
            switch step {
            case .slot(.value(let value)): results.append(value)
            case .slot(.scalars(let values)): results.append(try values.materialize(meter: &state.meter))
            case .slot(.box(let node)):
                switch node.storage {
                case .unset: throw EncodingError.invalidValue("unset", .init(codingPath: [], debugDescription: "No value was encoded"))
                case .value(let value): results.append(value)
                case .keyed:
                    var keys: [JSONKey] = []
                    keys.reserveCapacity(node.members.count)
                    for (key, _) in node.members { try state.meter.work(); try state.meter.retain(JSONLogicalWeights.arraySlot); keys.append(key) }
                    pending.append(.object(keys))
                    for (_, slot) in node.members.reversed() { try state.meter.work(); try state.meter.retain(16); pending.append(.slot(slot)) }
                case .unkeyed(let slots):
                    pending.append(.array(slots.count))
                    for slot in slots.reversed() { try state.meter.work(); try state.meter.retain(16); pending.append(.slot(slot)) }
                }
            case .object(let keys):
                var members: [JSONMember] = []
                members.reserveCapacity(keys.count)
                for (key, value) in zip(keys, results.suffix(keys.count)) {
                    try state.meter.work(); try state.meter.retain(JSONLogicalWeights.member); members.append(JSONMember(key, value: value))
                }
                results.removeLast(keys.count); results.append(.object(try JSONObject.indexed(admitted: members, meter: &state.meter)))
            case .array(let count):
                var values: [JSON] = []
                values.reserveCapacity(count)
                for value in results.suffix(count) { try state.meter.work(); try state.meter.retain(JSONLogicalWeights.arraySlot); values.append(value) }
                results.removeLast(count); results.append(.array(values))
            }
        }
        guard results.count == 1 else { throw JSONFailure(.configuration, code: .invalidOperation) }
        return results[0]
    }
}
/// A coding-path component kept unboxed until someone reads `codingPath`.
package enum JSONEncodingPathKey {
    case root, key(any CodingKey), index(Int)
    /// The path of a tree detached from a streaming encoder.
    case prefix([any CodingKey])
}
package final class JSONNativeEncoder: Encoder {
    // `box` and `pathKey` change only when a finished child encoder is reused
    // (`child(_:)`/`recycle(_:)`), the same invocation-confined borrows as the tree.
    @exclusivity(unchecked) private var storedBox: JSONEncodingBox
    package var box: JSONEncodingBox { _read { yield unsafe storedBox } }
    package let state: JSONCodingState
    /// The coding path is a parent chain, built into an array only when read.
    private let parent: JSONNativeEncoder?
    @exclusivity(unchecked) private var storedPathKey: JSONEncodingPathKey
    private var pathKey: JSONEncodingPathKey { _read { yield unsafe storedPathKey } }
    package let depth: Int
    package var codingPath: [any CodingKey] { path(appending: nil) }
    package var userInfo: [CodingUserInfoKey: Any] { state.bridgedUserInfo }
    package init(box: JSONEncodingBox, state: JSONCodingState) {
        unsafe storedBox = box; self.state = state; parent = nil; unsafe storedPathKey = .root; depth = 0
    }
    /// The root of a tree that a streaming encoder places at `path` and `depth`.
    package init(detached box: JSONEncodingBox, state: JSONCodingState, path: [any CodingKey], depth: Int) {
        unsafe storedBox = box; self.state = state; parent = nil; unsafe storedPathKey = .prefix(path); self.depth = depth
    }
    /// A root child in a streaming document has exactly one path component.
    /// Its box remains in the document even when the encoder itself is reused.
    private init(detached box: JSONEncodingBox, state: JSONCodingState, key: JSONEncodingPathKey, depth: Int) {
        unsafe storedBox = box; self.state = state; parent = nil; unsafe storedPathKey = key; self.depth = depth
    }
    package static func detachedRootChild(box: JSONEncodingBox, state: JSONCodingState, key: JSONEncodingPathKey, depth: Int, reuse: Bool = false) -> JSONNativeEncoder {
        if reuse, let spare = state.takeSpareEncoder(depth: depth), spare.parent == nil {
            unsafe spare.storedBox = box; unsafe spare.storedPathKey = key
            return spare
        }
        return .init(detached: box, state: state, key: key, depth: depth)
    }
    package static func recycleDetachedRootChild(_ child: inout JSONNativeEncoder) {
        // This is deliberately checked after the callback. A retained container
        // or descendant also retains its encoder and prevents reuse.
        if isKnownUniquelyReferenced(&child) { child.state.keepSpareEncoder(child, depth: child.depth) }
    }
    private init(box: JSONEncodingBox, state: JSONCodingState, parent: JSONNativeEncoder, key: JSONEncodingPathKey) {
        unsafe storedBox = box; self.state = state; self.parent = parent; unsafe storedPathKey = key; depth = parent.depth + 1
    }
    /// The coding path of this encoder, optionally followed by a child key.
    package func path(appending child: JSONEncodingPathKey?) -> [any CodingKey] {
        var keys: [any CodingKey] = []
        if let child { Self.append(child, to: &keys) }
        var node: JSONNativeEncoder? = self
        while let current = node { Self.append(current.pathKey, to: &keys); node = current.parent }
        return keys.reversed()
    }
    /// Appends in leaf-to-root order.
    package static func append(_ key: JSONEncodingPathKey, to keys: inout [any CodingKey]) {
        switch key {
        case .root: break
        case .prefix(let path): keys.append(contentsOf: path.reversed())
        case .key(let key): keys.append(key)
        case .index(let index): keys.append(JSONCodingKey(index: index))
        }
    }
    package func container<Key: CodingKey>(keyedBy type: Key.Type) -> KeyedEncodingContainer<Key> {
        state.latch {
            try state.check()
            switch box.storage {
            case .unset: try state.meter.charge(.nodes); box.storage = .keyed
            case .keyed: break
            default: throw EncodingError.invalidValue("container", .init(codingPath: codingPath, debugDescription: "Conflicting containers"))
            }
        }
        return KeyedEncodingContainer(JSONKeyedEncodingContainer<Key>(encoder: self))
    }
    package func unkeyedContainer() -> any UnkeyedEncodingContainer {
        state.latch {
            try state.check()
            switch box.storage {
            case .unset: try state.meter.charge(.nodes); box.storage = .unkeyed([])
            case .unkeyed: break
            default: throw EncodingError.invalidValue("container", .init(codingPath: codingPath, debugDescription: "Conflicting containers"))
            }
        }
        return JSONUnkeyedEncodingContainer(encoder: self)
    }
    package func singleValueContainer() -> any SingleValueEncodingContainer { JSONSingleEncodingContainer(encoder: self) }
    package func set(_ value: JSON) throws {
        try state.check(); try Self.admitElements(of: value, below: depth, state: state)
        try JSONAdmission.value(value, meter: &state.meter, owned: true)
        guard case .unset = box.storage else { throw EncodingError.invalidValue(value, .init(codingPath: codingPath, debugDescription: "Value encoded twice")) }
        box.storage = .value(value)
    }
    package func encode<T: Encodable>(_ value: T) throws {
        if let scalar = try Self.scalar(value, depth: depth, state: state, path: { self.codingPath }) { try set(scalar) }
        else { try Self.encodeCaller(value, to: self) }
    }
    /// Runs the caller's `encode(to:)`; string-keyed dictionaries keep their keys
    /// under a key strategy.
    @inline(__always) package static func encodeCaller<T: Encodable>(_ value: T, to encoder: JSONNativeEncoder) throws {
        if !encoder.state.plainKeys, let dictionary = value as? any JSONVerbatimKeyedEncodable {
            try dictionary.encodeVerbatimKeys(to: encoder); return
        }
        try value.encode(to: encoder)
    }
    /// The finished value of a type the encoder writes itself, or nil for any other type.
    ///
    /// Type identity is compared first, so other types pay no dynamic cast.
    package static func scalar<T: Encodable>(_ value: T, depth: Int, state: JSONCodingState, path: () -> [any CodingKey]) throws -> JSON? {
        let type = ObjectIdentifier(T.self)
        if type == ObjectIdentifier(Double.self) { let value = JSONSameType.cast(value, to: Double.self); return try floating(value, state: state, path: path) }
        if type == ObjectIdentifier(String.self) { let value = JSONSameType.cast(value, to: String.self); return .string(value) }
        if type == ObjectIdentifier(Int.self) { let value = JSONSameType.cast(value, to: Int.self); return .number(JSONNumber(integer: value)) }
        if type == ObjectIdentifier(Bool.self) { let value = JSONSameType.cast(value, to: Bool.self); return .boolean(value) }
        if type == ObjectIdentifier(Float.self) { let value = JSONSameType.cast(value, to: Float.self); return try floating(value, state: state, path: path) }
        if type == ObjectIdentifier(Int64.self) { let value = JSONSameType.cast(value, to: Int64.self); return .number(JSONNumber(integer: value)) }
        if type == ObjectIdentifier(UInt64.self) { let value = JSONSameType.cast(value, to: UInt64.self); return .number(JSONNumber(integer: value)) }
        if type == ObjectIdentifier(JSON.self) { let value = JSONSameType.cast(value, to: JSON.self); return value }
        if type == ObjectIdentifier(JSONNumber.self) { let value = JSONSameType.cast(value, to: JSONNumber.self); return .number(value) }
        // Foundation's JSON coders write Decimal as a number and URL as its absolute string (#165).
        if type == ObjectIdentifier(Decimal.self), var decimal = value as? Decimal {
            guard !decimal.isNaN else { throw EncodingError.invalidValue(decimal, .init(codingPath: path(), debugDescription: "NaN Decimal")) }
            return .number(try JSONNumber.parse(JSONDecimalBridge.text(&decimal), meter: &state.meter))
        }
        if type == ObjectIdentifier(URL.self), let url = value as? URL { return .string(url.absoluteString) }
        // Arrays of plain scalars become one finished array value, without a container,
        // child encoders or per-element dispatch (Foundation's JSONEncoder does the same).
        if type == ObjectIdentifier([Double].self) { let values = JSONSameType.cast(value, to: [Double].self);
            return .array(try floatingElements(values, depth: depth, state: state, path: path))
        }
        if type == ObjectIdentifier([Int].self) { let values = JSONSameType.cast(value, to: [Int].self); return .array(values.map { .number(JSONNumber(integer: $0)) }) }
        if type == ObjectIdentifier([String].self) { let values = JSONSameType.cast(value, to: [String].self); return .array(values.map { .string($0) }) }
        if type == ObjectIdentifier([Bool].self) { let values = JSONSameType.cast(value, to: [Bool].self); return .array(values.map { .boolean($0) }) }
        if type == ObjectIdentifier([Float].self) { let values = JSONSameType.cast(value, to: [Float].self);
            return .array(try floatingElements(values, depth: depth, state: state, path: path))
        }
        if type == ObjectIdentifier([Int64].self) { let values = JSONSameType.cast(value, to: [Int64].self); return .array(values.map { .number(JSONNumber(integer: $0)) }) }
        if type == ObjectIdentifier(Data.self), let data = value as? Data {
            switch state.options.dataStrategy {
            case .deferredToData: break
            case .custom(let encode, _): return try strategyValue(encode(data), depth: depth, state: state)
            case .base64:
                let encoded = try JSONBase64.encode(data, meter: &state.meter)
                try state.meter.release(encoded.bytes)
                return .string(encoded.text)
            }
        }
        if type == ObjectIdentifier(Date.self), let date = value as? Date {
            switch state.options.dateStrategy {
            case .deferredToDate: break
            case .custom(let encode, _): return try strategyValue(encode(date), depth: depth, state: state)
            case .secondsSince1970: return try floating(date.timeIntervalSince1970, state: state, path: path)
            case .millisecondsSince1970: return try floating(date.timeIntervalSince1970 * 1000, state: state, path: path)
            case .iso8601:
                let seconds = date.timeIntervalSince1970
                guard seconds.isFinite, seconds >= -62_167_219_200, seconds < 253_402_300_800 else {
                    throw EncodingError.invalidValue(date, .init(codingPath: path(), debugDescription: "ISO-8601 year must be 0000...9999"))
                }
                try state.meter.retain(128); try state.meter.checkpoint()
                let text = date.ISO8601Format(.iso8601.year().month().day().timeZone(separator: .colon).time(includingFractionalSeconds: true))
                try state.meter.checkpoint(); try state.meter.release(128)
                return .string(text)
            }
        }
        return nil
    }
    /// A caller strategy's value, with its nested levels checked against the depth ceiling.
    private static func strategyValue(_ value: JSON, depth: Int, state: JSONCodingState) throws -> JSON {
        try admitElements(of: value, below: depth, state: state)
        return value
    }
    package func floating<T: BinaryFloatingPoint>(_ value: T) throws {
        try set(Self.floating(value, state: state, path: { self.codingPath }))
    }
    /// Elements of a floating-point array stored at `depth`: the element level is
    /// checked first and a nonfinite element reports its index, as element-wise encoding would.
    private static func floatingElements<T: BinaryFloatingPoint>(_ values: [T], depth: Int, state: JSONCodingState, path: () -> [any CodingKey]) throws -> [JSON] {
        if !values.isEmpty { try state.meter.require(.maxDepth, UInt64(depth) + 1) }
        var result: [JSON] = []
        result.reserveCapacity(values.count)
        for (index, value) in values.enumerated() {
            result.append(try floating(value, state: state, path: { path() + [JSONCodingKey(index: index)] }))
        }
        return result
    }
    package static func floating<T: BinaryFloatingPoint>(_ value: T, state: JSONCodingState, path: () -> [any CodingKey]) throws -> JSON {
        guard value.isFinite else {
            if let text = state.options.nonFiniteText(value) { return .string(text) }
            throw EncodingError.invalidValue(value, .init(codingPath: path(), debugDescription: "Nonfinite JSON number"))
        }
        // A Double's shortest digits come straight from its bits; the number is
        // constructed, so it has no lexeme and writes in the normalized spelling.
        // It keeps its floating-point identity (`isFloatingPoint`) without a lexeme.
        // Negative zero takes the text path below, so its lexeme `-0.0` keeps the
        // sign that the decimal value (one zero) does not carry.
        if T.significandBitCount == 52, !(value == 0 && value.sign == .minus),
           let small = SmallDecimal(shortest: Double(value)) {
            return .number(JSONNumber(small: small, floatingPoint: true))
        }
        // Swift's shortest round-trip spelling, without a dynamic cast for Float and Double.
        let text: String
        switch T.significandBitCount {
        case 52: text = Double(value).description
        case 23: text = Float(value).description
        default: text = String(describing: value)
        }
        // Swift's spelling is at most 24 bytes; storing the value admits and charges it.
        return .number(try JSONNumber.unadmitted(text, meter: &state.meter).markedFloatingPoint)
    }
    /// The depth ceiling for the elements of a finished scalar array stored at `depth`:
    /// they sit one level deeper, as they would under an unkeyed container.
    package static func admitElements(of value: JSON, below depth: Int, state: JSONCodingState) throws {
        if case .array(let values) = value, !values.isEmpty { try state.meter.require(.maxDepth, UInt64(depth) + 1) }
    }
    /// Charges a child level: the depth ceiling and one node.
    package func admitChild(checked: Bool = false) throws {
        if !checked { try state.check() }
        try state.meter.require(.maxDepth, UInt64(depth) + 1)
        try state.meter.retain(JSONLogicalWeights.node)
    }
    package func child(_ key: JSONEncodingPathKey) throws -> JSONNativeEncoder {
        try admitChild()
        if let child = state.takeSpareEncoder(depth: depth + 1), child.parent === self {
            unsafe child.storedBox = JSONEncodingBox(); unsafe child.storedPathKey = key
            return child
        }
        return .init(box: JSONEncodingBox(), state: state, parent: self, key: key)
    }
    /// Keeps a child whose value is encoded for this encoder's next child, unless a
    /// container or caller still references it (Foundation reuses sub-encoders alike).
    package func recycle(_ child: inout JSONNativeEncoder) {
        if isKnownUniquelyReferenced(&child) { state.keepSpareEncoder(child, depth: child.depth) }
    }
}
