// SPDX-License-Identifier: Apache-2.0
import JSON

/// Flat, immutable transfer value for the internal Detailed capture path.
/// Rendering and structural reduction remain separate D01.3 operations.
package struct JSONDetailedFragment: Sendable {
    package struct Unit: Sendable {
        let instanceLocation: JSONPointer
        let keywordLocation: JSONPointer
        let absoluteKeywordLocation: JSONSchemaURI
        var valid: Bool
        var errorKeyword: JSONKey?
        var annotationValue: JSON?
        var diagnosticsComplete = true
        var children: [Int] = []
    }
    let units: [Unit]
    var diagnosticsComplete: Bool { units[0].diagnosticsComplete }
    var isValid: Bool { units[0].valid }
}

/// Invocation-owned, non-Sendable scratch arena. IDs are local occurrence
/// identities, not schema identities. Tombstones retain their slot reservation
/// until transfer; payload and edge storage is retired when discarded.
final class JSONDetailedArena {
    typealias Unit = JSONDetailedFragment.Unit
    typealias Keyword = JSONSchemaPlan.Keyword
    typealias Location = (JSONPointer, JSONPointer, JSONSchemaURI)
    static let unitBytes: UInt64 = 64
    static let slotBytes: UInt64 = 128 // unit plus scratch ownership metadata
    static let edgeBytes = JSONLogicalWeights.arraySlot

    private struct Slot {
        var unit: Unit
        let group: Keyword?
        var payloadBytes: UInt64
        var annotationBytes: UInt64 = 0
        var missingErrors = false
        var missingAnnotations = false
    }
    private var slots: [Slot?] = []
    private var liveSlots = 0

    func add(_ location: Location, group: Keyword? = nil, payloadBytes: UInt64,
             valid: Bool = true, meter: inout JSONWorkMeter) throws -> Int {
        try meter.work(); try meter.retain(Self.slotBytes)
        let id = slots.count
        slots.append(.init(unit: .init(instanceLocation: location.0, keywordLocation: location.1,
                                       absoluteKeywordLocation: location.2, valid: valid),
                           group: group, payloadBytes: payloadBytes))
        liveSlots += 1
        return id
    }
    func append(_ child: Int, to parent: Int, meter: inout JSONWorkMeter) throws {
        try meter.work(); try meter.retain(Self.edgeBytes)
        slots[parent]!.unit.children.append(child)
    }
    func valid(_ id: Int) -> Bool { slots[id]!.unit.valid }
    func setValid(_ id: Int, _ valid: Bool) { slots[id]!.unit.valid = valid }
    func complete(_ id: Int) -> Bool { slots[id]!.unit.diagnosticsComplete }
    func hasPayload(_ id: Int) -> Bool { slots[id]!.unit.errorKeyword != nil || slots[id]!.unit.annotationValue != nil }
    func hasChildren(_ id: Int) -> Bool { !slots[id]!.unit.children.isEmpty }
    func hasEvidence(_ id: Int) -> Bool { hasPayload(id) || hasChildren(id) }
    func groupKeyword(_ id: Int) -> Keyword? { slots[id]!.group }
    func childCount(_ id: Int) -> Int { slots[id]!.unit.children.count }
    func child(_ id: Int, _ offset: Int) -> Int { slots[id]!.unit.children[offset] }

    func group(_ keyword: Keyword, in parent: Int, meter: inout JSONWorkMeter) throws -> Int? {
        for id in slots[parent]!.unit.children {
            try meter.work()
            if slots[id]!.group == keyword { return id }
        }
        return nil
    }
    func omit(_ id: Int, polarity: Bool, meter: inout JSONWorkMeter) throws {
        try meter.work()
        if polarity { slots[id]!.missingAnnotations = true }
        else { slots[id]!.missingErrors = true }
        slots[id]!.unit.diagnosticsComplete = false
    }
    func error(_ key: JSONKey, at id: Int, bytes: UInt64, meter: inout JSONWorkMeter) throws {
        try meter.work()
        slots[id]!.payloadBytes = try meter.adding(.retainedBytes, slots[id]!.payloadBytes, bytes)
        slots[id]!.unit.errorKeyword = key
        slots[id]!.unit.valid = false
    }
    func annotation(_ value: JSON, at id: Int, bytes: UInt64, annotationBytes: UInt64,
                    meter: inout JSONWorkMeter) throws {
        try meter.work()
        slots[id]!.payloadBytes = try meter.adding(.retainedBytes, slots[id]!.payloadBytes, bytes)
        slots[id]!.annotationBytes = try meter.adding(.annotationBytes, slots[id]!.annotationBytes, annotationBytes)
        slots[id]!.unit.annotationValue = value
    }

    /// Destroy a detached subtree iteratively. Slot capacity remains charged.
    func drop(_ root: Int, meter: inout JSONWorkMeter) throws {
        try meter.retain(Self.edgeBytes)
        var pending = [root]
        while let id = pending.popLast() {
            try meter.work(); try meter.release(Self.edgeBytes)
            guard let slot = slots[id] else { throw JSONSchemaEvaluationFailure(.backend) }
            for child in slot.unit.children {
                try meter.work(); try meter.retain(Self.edgeBytes); pending.append(child)
            }
            slots[id] = nil; liveSlots -= 1
            try meter.release(UInt64(slot.unit.children.count) * Self.edgeBytes)
            try meter.release(slot.payloadBytes)
            try meter.releaseAnnotationState(slot.annotationBytes)
        }
    }

    /// Select children of one polarity after the semantic decision. Nil means
    /// discard every speculative branch (e.g. exclusivity failure), without
    /// propagating their omissions. Empty incomplete children propagate only
    /// their completeness bit, never fabricated output or orphan leaves.
    func select(_ id: Int, keeping polarity: Bool?, meter: inout JSONWorkMeter) throws {
        let count = childCount(id)
        var write = 0
        for read in 0..<count {
            try meter.work()
            let next = child(id, read)
            if let polarity, valid(next) == polarity {
                if !complete(next) { try omit(id, polarity: polarity, meter: &meter) }
                if hasEvidence(next) {
                    slots[id]!.unit.children[write] = next; write += 1
                    continue
                }
            }
            try drop(next, meter: &meter)
        }
        slots[id]!.unit.children.removeLast(count - write)
        try meter.release(UInt64(count - write) * Self.edgeBytes)
        if polarity == nil {
            slots[id]!.missingErrors = false; slots[id]!.missingAnnotations = false
        }
        let valid = valid(id)
        slots[id]!.unit.diagnosticsComplete = valid ? !slots[id]!.missingAnnotations : !slots[id]!.missingErrors
    }

    /// A structural wrapper that cannot fit the optional diagnostic budget
    /// loses its entire subtree, not just its coordinate. Retain its omission
    /// bit until its owning parent chooses the relevant polarity.
    func omitWrapper(_ id: Int, meter: inout JSONWorkMeter) throws {
        guard !hasPayload(id) else { throw JSONSchemaEvaluationFailure(.backend) }
        try select(id, keeping: nil, meter: &meter)
        try omit(id, polarity: valid(id), meter: &meter)
    }

    /// Transfer only the retained tree. Both arena and output slot/edge
    /// reservations coexist until the old arrays are relinquished. Payloads
    /// alias their admitted immutable storage. No recursive owning tree.
    func transfer(meter: inout JSONWorkMeter) throws -> JSONDetailedFragment {
        struct Visit { let old: Int; let parent: Int? }
        try meter.retain(Self.edgeBytes * 2)
        var pending = [Visit(old: 0, parent: nil)]
        var units: [Unit] = []
        var oldEdges: UInt64 = 0
        while let visit = pending.popLast() {
            try meter.work(); try meter.release(Self.edgeBytes * 2)
            guard let slot = slots[visit.old] else { throw JSONSchemaEvaluationFailure(.backend) }
            let index = units.count
            try meter.retain(Self.unitBytes)
            var unit = slot.unit; unit.children = []
            units.append(unit)
            if let parent = visit.parent {
                try meter.retain(Self.edgeBytes); units[parent].children.append(index)
            }
            for child in slot.unit.children.reversed() {
                try meter.work(); try meter.retain(Self.edgeBytes * 2)
                pending.append(.init(old: child, parent: index))
                oldEdges = try meter.adding(.retainedBytes, oldEdges, Self.edgeBytes)
            }
        }
        guard units.count == liveSlots else { throw JSONSchemaEvaluationFailure(.backend) }
        let capacity = UInt64(slots.count) * Self.slotBytes
        slots.removeAll(keepingCapacity: false); liveSlots = 0
        try meter.release(capacity); try meter.release(oldEdges)
        try meter.checkpoint()
        return .init(units: units)
    }
}
