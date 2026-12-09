// SPDX-License-Identifier: Apache-2.0
import JSON

/// Sparse immutable arena. Only indices reachable from slot zero are output.
/// Retired slots keep their reservation but no longer own their payload/edges.
package struct JSONDetailedFragment: Sendable {
    package struct Unit: Sendable {
        let instanceLocation: JSONPointer
        let keywordLocation: JSONPointer
        let absoluteKeywordLocation: JSONSchemaURI
        var valid: Bool
        var errorKeyword: JSONKey?
        var annotation: JSON? = nil
        var children: [Int] = []
        var complete = true
        var group: JSONSchemaPlan.Keyword? = nil
        var omitted = false
        var retired = false
        var payloadBytes: UInt64 = 0
        var edgeReservation: UInt64 = 0
    }

    // Version-two logical slot reservation, including ownership/disposition metadata.
    static let unitBytes: UInt64 = 112
    static let edgeBytes: UInt64 = JSONLogicalWeights.arraySlot
    fileprivate(set) var units: [Unit]
    var diagnosticsComplete: Bool { units[0].complete }
    var isValid: Bool { units[0].valid }
}

/// One invocation-owned mutable arena; never shared between validators or tasks.
/// Frame handles are integer identities, not recursive fragments or COW copies.
package final class JSONDetailedArena {
    private var fragment: JSONDetailedFragment
    private typealias Unit = JSONDetailedFragment.Unit
    private static let unitBytes = JSONDetailedFragment.unitBytes
    private static let edgeBytes = JSONDetailedFragment.edgeBytes

    init(root: (JSONPointer, JSONPointer, JSONSchemaURI), owned: UInt64, meter: inout JSONWorkMeter) throws {
        try meter.work(); try meter.retain(Self.unitBytes)
        fragment = .init(units: [.init(instanceLocation: root.0, keywordLocation: root.1,
                                      absoluteKeywordLocation: root.2, valid: true, payloadBytes: owned)])
    }

    func occurrence(at location: (JSONPointer, JSONPointer, JSONSchemaURI), owned: UInt64,
                    meter: inout JSONWorkMeter) throws -> Int {
        try meter.work(); try meter.retain(Self.unitBytes)
        let index = fragment.units.count
        fragment.units.append(.init(instanceLocation: location.0, keywordLocation: location.1,
                                    absoluteKeywordLocation: location.2, valid: true, payloadBytes: owned))
        return index
    }

    func omit(_ index: Int, meter: inout JSONWorkMeter) throws {
        try meter.work(); fragment.units[index].complete = false
    }

    func recordError(_ key: JSONKey, at index: Int, owned: UInt64, meter: inout JSONWorkMeter) throws {
        try meter.work()
        fragment.units[index].errorKeyword = key
        fragment.units[index].payloadBytes += owned
        fragment.units[index].valid = false
    }

    func appendError(_ key: JSONKey, to parent: Int, at location: (JSONPointer, JSONPointer, JSONSchemaURI),
                     owned: UInt64, meter: inout JSONWorkMeter) throws {
        let child = try occurrence(at: location, owned: owned, meter: &meter)
        try recordError(key, at: child, owned: 0, meter: &meter)
        try link(child, to: parent, meter: &meter)
    }

    func recordAnnotation(_ value: JSON, at index: Int, owned: UInt64, meter: inout JSONWorkMeter) throws {
        try meter.work()
        guard fragment.units[index].valid, fragment.units[index].annotation == nil,
              fragment.units[index].errorKeyword == nil else { throw JSONSchemaEvaluationFailure(.backend) }
        fragment.units[index].annotation = value
        fragment.units[index].payloadBytes += owned
    }

    func appendAnnotation(_ value: JSON, to parent: Int, at location: (JSONPointer, JSONPointer, JSONSchemaURI),
                          owned: UInt64, meter: inout JSONWorkMeter) throws {
        let child = try occurrence(at: location, owned: owned, meter: &meter)
        try recordAnnotation(value,at: child,owned: 0,meter: &meter)
        try link(child,to: parent,meter: &meter)
    }

    private func link(_ child: Int, to parent: Int, meter: inout JSONWorkMeter) throws {
        try meter.work(); try meter.retain(Self.edgeBytes)
        fragment.units[parent].edgeReservation += Self.edgeBytes
        fragment.units[parent].children.append(child)
    }

    func group(_ keyword: JSONSchemaPlan.Keyword, in parent: Int, valid: Bool = false, meter: inout JSONWorkMeter) throws -> Int? {
        for child in fragment.units[parent].children {
            try meter.work()
            if fragment.units[child].group == keyword, fragment.units[child].valid == valid { return child }
        }
        return nil
    }

    func makeGroup(_ keyword: JSONSchemaPlan.Keyword, in parent: Int,
                   location: (JSONPointer, JSONPointer, JSONSchemaURI)?, owned: UInt64, valid: Bool = false,
                   meter: inout JSONWorkMeter) throws -> Int {
        // A refused optional group gets only bounded internal bookkeeping.
        // Its omission is not propagated until the semantic branch is selected.
        let root = (fragment.units[0].instanceLocation, fragment.units[0].keywordLocation, fragment.units[0].absoluteKeywordLocation)
        let index = try occurrence(at: location ?? root,
                                   owned: owned, meter: &meter)
        fragment.units[index].group = keyword
        fragment.units[index].valid = valid
        if location == nil {
            fragment.units[index].omitted = true
            fragment.units[index].complete = false
        }
        try link(index, to: parent, meter: &meter)
        return index
    }

    func groupOmitted(_ index: Int) -> Bool { fragment.units[index].omitted }
    func hasEvidence(_ index: Int) -> Bool {
        fragment.units[index].errorKeyword != nil || fragment.units[index].annotation != nil || !fragment.units[index].children.isEmpty
    }
    func hasLocalError(_ index: Int) -> Bool { fragment.units[index].errorKeyword != nil }
    func isComplete(_ index: Int) -> Bool { fragment.units[index].complete }

    /// The child is closed before transfer. Group completeness remains speculative.
    func attach(_ child: Int, to parent: Int, meter: inout JSONWorkMeter) throws {
        try meter.work()
        if !fragment.units[child].complete { fragment.units[parent].complete = false }
        if fragment.units[parent].omitted || !hasEvidence(child) {
            try retire(child, meter: &meter)
        } else {
            try link(child, to: parent, meter: &meter)
        }
    }

    // A reference is already the actual dereferenced occurrence. Its parent
    // can still change polarity, so defer completeness transfer until close.
    func attachOccurrence(_ child: Int, to parent: Int, meter: inout JSONWorkMeter) throws {
        try meter.work()
        if hasEvidence(child) || !isComplete(child) {
            try link(child,to: parent,meter: &meter)
        } else { try retire(child,meter: &meter) }
    }

    private func unlink(at offset: Int, from parent: Int, meter: inout JSONWorkMeter) throws -> Int {
        // Array storage can retain capacity after removal. Keep its reservation
        // until the owning array is actually abandoned.
        try meter.work(UInt64(fragment.units[parent].children.count - offset))
        return fragment.units[parent].children.remove(at: offset)
    }

    func discardGroup(_ keyword: JSONSchemaPlan.Keyword, in parent: Int, valid: Bool = false, meter: inout JSONWorkMeter) throws {
        for i in fragment.units[parent].children.indices {
            try meter.work()
            let child = fragment.units[parent].children[i]
            if fragment.units[child].group == keyword, fragment.units[child].valid == valid {
                let detached = try unlink(at: i, from: parent, meter: &meter)
                try retire(detached, meter: &meter)
                return
            }
        }
    }

    /// Iterative retirement. Slot capacity remains charged, while actual payloads
    /// and edge arrays are abandoned before their logical ownership is released.
    func retire(_ index: Int, meter: inout JSONWorkMeter) throws {
        guard index != 0 else { throw JSONSchemaEvaluationFailure(.backend) }
        try meter.retain(Self.edgeBytes)
        var pending = [index]
        var scratch = Self.edgeBytes
        while let current = pending.popLast() {
            try meter.work()
            guard !fragment.units[current].retired else { throw JSONSchemaEvaluationFailure(.backend) }
            for child in fragment.units[current].children {
                try meter.work(); try meter.retain(Self.edgeBytes)
                scratch += Self.edgeBytes; pending.append(child)
            }
            let bytes = fragment.units[current].payloadBytes + fragment.units[current].edgeReservation
            let root = (fragment.units[0].instanceLocation, fragment.units[0].keywordLocation, fragment.units[0].absoluteKeywordLocation)
            fragment.units[current] = .init(instanceLocation: root.0, keywordLocation: root.1,
                                            absoluteKeywordLocation: root.2,
                                            valid: false, retired: true)
            try meter.release(bytes)
        }
        pending = []
        try meter.release(scratch)
    }

    private func clearChildren(_ index: Int, meter: inout JSONWorkMeter) throws {
        while let child = fragment.units[index].children.popLast() {
            try meter.work(); try retire(child, meter: &meter)
        }
        fragment.units[index].children = []
        let bytes = fragment.units[index].edgeReservation
        fragment.units[index].edgeReservation = 0
        try meter.release(bytes)
    }

    func omitWrapper(_ index: Int, meter: inout JSONWorkMeter) throws {
        try clearChildren(index, meter: &meter)
        try omit(index, meter: &meter)
    }

    func close(_ index: Int, valid: Bool, meter: inout JSONWorkMeter) throws {
        try meter.work(); try meter.checkpoint()
        fragment.units[index].valid = valid
        // A frame may have accumulated both polarities. Select before
        // propagating completeness: discarded evidence cannot poison output.
        var offset = 0
        while offset < fragment.units[index].children.count {
            try meter.work()
            let child = fragment.units[index].children[offset]
            let relevant = fragment.units[child].valid == valid
            if relevant && !fragment.units[child].complete { fragment.units[index].complete = false }
            if !relevant || !hasEvidence(child) {
                let detached = try unlink(at: offset, from: index, meter: &meter)
                try retire(detached, meter: &meter)
            } else { offset += 1 }
        }
    }

    func result() -> JSONDetailedFragment { fragment }
}
