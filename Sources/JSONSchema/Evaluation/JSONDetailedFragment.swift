// SPDX-License-Identifier: Apache-2.0
import JSON

/// Internal D01.1 arena fragment. No recursive owning node or public API.
/// Root slot zero is mandatory; actual assertion leaves are ordered children.
/// D01.2 will extend ownership to actual child applications and dispositions.
package struct JSONDetailedFragment: Sendable {
    package struct Unit: Sendable {
        let instanceLocation: JSONPointer
        let keywordLocation: JSONPointer
        let absoluteKeywordLocation: JSONSchemaURI
        var valid: Bool
        var errorKeyword: JSONKey?
        var children: [Int] = []
    }

    // Fixed version-one logical reservation per unit, including its list header;
    // each additional child slot is charged separately. Coordinates are admitted
    // by the existing metered location builder. No allocation/RSS equivalence.
    static let unitBytes: UInt64 = 64
    static let edgeBytes: UInt64 = JSONLogicalWeights.arraySlot
    private(set) var units: [Unit]
    private(set) var diagnosticsComplete = true
    var isValid: Bool { units[0].valid }

    init(root: (JSONPointer, JSONPointer, JSONSchemaURI), meter: inout JSONWorkMeter) throws {
        try meter.work(); try meter.retain(Self.unitBytes)
        units = [.init(instanceLocation: root.0, keywordLocation: root.1,
                       absoluteKeywordLocation: root.2, valid: true)]
    }

    mutating func omit(meter: inout JSONWorkMeter) throws { try meter.work(); diagnosticsComplete = false }

    mutating func recordRootError(_ key: JSONKey, meter: inout JSONWorkMeter) throws {
        try meter.work()
        units[0].errorKeyword = key
    }

    mutating func appendError(_ key: JSONKey, at location: (JSONPointer, JSONPointer, JSONSchemaURI),
                              meter: inout JSONWorkMeter) throws {
        try meter.work(2)
        try meter.retain(Self.unitBytes)
        try meter.retain(Self.edgeBytes)
        let index = units.count
        units.append(.init(instanceLocation: location.0, keywordLocation: location.1,
                           absoluteKeywordLocation: location.2, valid: false, errorKeyword: key))
        units[0].children.append(index)
    }

    mutating func finish(valid: Bool, meter: inout JSONWorkMeter) throws {
        try meter.work(); try meter.checkpoint()
        units[0].valid = valid
    }
}
