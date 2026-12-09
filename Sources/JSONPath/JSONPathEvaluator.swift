// SPDX-License-Identifier: Apache-2.0
import JSON

// Internal Q01.2 result; locations identify occurrences in the supplied root.
// Value payloads alias the caller's immutable JSON; no source is mutated.
package struct JSONPathMatch: Sendable {
    package let value: JSON
    package let location: [JSONLocationComponent]
    package let normalizedPath: String
}

package enum JSONPathEvaluator {
    package static func evaluate(_ root: JSON, using plan: JSONPathPlan,
                                 limits: JSONLimits = .balanced)
        throws -> JSONOperationReport<[JSONPathMatch]> {
        try Task.checkCancellation()
        try limits.validate()
        let meter = try JSONWorkMeter(limits: limits, domain: .core)
        var invocation = Invocation(meter: meter)
        return try invocation.evaluate(root, plan: plan)
    }

    private struct Node {
        let value: JSON
        let location: [JSONLocationComponent]
        let path: [UInt8]
        let componentBytes: UInt64
        // All three charges were admitted before constructing this occurrence.
        var weight: UInt64 { JSONLogicalWeights.node + componentBytes + UInt64(path.count) }
    }

    private struct Frame {
        let node: Node
        let ownsNode: Bool
        var nextChild = 0
    }

    private struct Invocation: ~Copyable {
        var meter: JSONWorkMeter

        mutating func work() throws { try meter.work(subsystem: .evaluationWorkUnits) }

        mutating func retainPlan(_ bytes: UInt64) throws {
            try meter.charge(.compiledPlanBytes, bytes)
            try meter.retain(bytes)
        }

        mutating func admit(_ plan: JSONPathPlan) throws {
            try retainPlan(JSONLogicalWeights.frame)
            for segment in plan.segments {
                try work(); try retainPlan(JSONLogicalWeights.frame)
                for selector in segment.selectors {
                    try work(); try retainPlan(JSONLogicalWeights.node)
                    if case .name(let key) = selector {
                        var count: UInt64 = 0
                        for _ in key.string.utf8 {
                            try work()
                            count += 1
                            try meter.require(.keyBytes, count)
                            try meter.charge(.aggregateTextBytes)
                            try retainPlan(1)
                        }
                    }
                }
            }
        }

        mutating func append(_ byte: UInt8, to path: inout [UInt8]) throws {
            try work()
            try meter.require(.pointerBytes, UInt64(path.count) + 1)
            try meter.require(.stringBytes, UInt64(path.count) + 1)
            try meter.retain(1)
            path.append(byte)
        }

        mutating func append<S: Sequence>(_ bytes: S, to path: inout [UInt8]) throws where S.Element == UInt8 {
            for byte in bytes { try append(byte, to: &path) }
        }

        func hex(_ nibble: UInt8) -> UInt8 { nibble < 10 ? 48 + nibble : 87 + nibble }

        mutating func child(_ value: JSON, part: JSONLocationComponent, of parent: Node) throws -> Node {
            try work()
            try meter.require(.pointerTokens, UInt64(parent.location.count) + 1)
            try meter.retain(JSONLogicalWeights.node)
            var componentBytes = try meter.adding(.retainedBytes, parent.componentBytes, JSONLogicalWeights.frame)
            try meter.retain(componentBytes)
            var location: [JSONLocationComponent] = []
            for component in parent.location { try work(); location.append(component) }
            location.append(part)

            var path: [UInt8] = []
            try append(parent.path, to: &path)
            try append(91, to: &path) // [
            switch part {
            case .index(let index):
                // A runtime index is a nonnegative machine Int; decimal conversion
                // uses bounded scratch even on a 64-bit host.
                try meter.retain(24)
                let digits = String(index)
                try append(digits.utf8, to: &path)
                try meter.release(24)
            case .key(let key):
                try append(39, to: &path) // '
                for byte in key.string.utf8 {
                    try work()
                    componentBytes = try meter.adding(.retainedBytes, componentBytes, 1)
                    try meter.retain(1) // conservative logical charge per path key alias
                    switch byte {
                    case 39, 92: try append(92, to: &path); try append(byte, to: &path)
                    case 8: try append([92, 98], to: &path)
                    case 9: try append([92, 116], to: &path)
                    case 10: try append([92, 110], to: &path)
                    case 12: try append([92, 102], to: &path)
                    case 13: try append([92, 114], to: &path)
                    case 0...31: try append([92, 117, 48, 48, hex(byte >> 4), hex(byte & 15)], to: &path)
                    default: try append(byte, to: &path)
                    }
                }
                try append(39, to: &path)
            }
            try append(93, to: &path) // ]
            return Node(value: value, location: location, path: path, componentBytes: componentBytes)
        }

        // Return a child in array/insertion order without allocating a child list.
        func childAt(_ value: JSON, _ index: Int) -> (JSONLocationComponent, JSON)? {
            switch value {
            case .array(let array) where index < array.count: return (.index(index), array[index])
            case .object(let object) where index < object.count:
                let member = object[index]; return (.key(member.key), member.value)
            default: return nil
            }
        }

        mutating func apply(_ segment: JSONPathSegment, to node: Node, output: inout [Node]) throws {
            for selector in segment.selectors {
                try work()
                switch (selector, node.value) {
                case (.name(let key), .object(let object)):
                    if let value = try object.lookup(key.string, meter: &meter) {
                        output.append(try child(value, part: .key(key), of: node))
                    }
                case (.index(let raw), .array(let array)):
                    let count = Int64(array.count)
                    let index = raw < 0 ? count + raw : raw
                    if index >= 0 && index < count {
                        let i = Int(index)
                        output.append(try child(array[i], part: .index(i), of: node))
                    }
                case (.wildcard, _):
                    var index = 0
                    while let (part, value) = childAt(node.value, index) {
                        try work()
                        output.append(try child(value, part: part, of: node))
                        index += 1
                    }
                case (.slice(let start, let end, let step), .array(let array)):
                    try slice(array, of: node, start: start, end: end, step: step ?? 1, output: &output)
                default: break
                }
            }
        }

        func clipped(_ raw: Int64, length: Int64, lower: Int64, upper: Int64) -> Int64 {
            min(upper, max(lower, raw < 0 ? length + raw : raw))
        }

        mutating func slice(_ array: [JSON], of node: Node, start: Int64?, end: Int64?, step: Int64,
                            output: inout [Node]) throws {
            guard step != 0, !array.isEmpty else { return }
            let length = Int64(array.count)
            if step > 0 {
                var index = start.map { clipped($0, length: length, lower: 0, upper: length) } ?? 0
                let upper = end.map { clipped($0, length: length, lower: 0, upper: length) } ?? length
                while index < upper {
                    try work()
                    let i = Int(index)
                    output.append(try child(array[i], part: .index(i), of: node))
                    // Do not add a large step beyond the final admitted index.
                    if step >= upper - index { break }
                    index += step
                }
            } else {
                var index = start.map { clipped($0, length: length, lower: -1, upper: length - 1) } ?? (length - 1)
                // Omitted reverse end is the sentinel -1; explicit -1 is normalized.
                let lower = end.map { clipped($0, length: length, lower: -1, upper: length - 1) } ?? -1
                while index > lower {
                    try work()
                    let i = Int(index)
                    output.append(try child(array[i], part: .index(i), of: node))
                    if -step >= index - lower { break }
                    index += step
                }
            }
        }

        mutating func descendants(_ segment: JSONPathSegment, from input: Node, output: inout [Node]) throws {
            try meter.require(.evaluationFrames, 1)
            try meter.retain(JSONLogicalWeights.frame)
            var stack = [Frame(node: input, ownsNode: false)]
            try apply(segment, to: input, output: &output)
            while let top = stack.indices.last {
                try work()
                let frame = stack[top]
                guard let (part, value) = childAt(frame.node.value, frame.nextChild) else {
                    let finished = stack.removeLast()
                    try meter.release(JSONLogicalWeights.frame)
                    if finished.ownsNode { try meter.release(finished.node.weight) }
                    continue
                }
                try meter.require(.evaluationFrames, UInt64(stack.count) + 1)
                try meter.retain(JSONLogicalWeights.frame)
                stack[top].nextChild += 1
                let node = try child(value, part: part, of: frame.node)
                stack.append(Frame(node: node, ownsNode: true))
                try apply(segment, to: node, output: &output)
            }
        }

        mutating func evaluate(_ root: JSON, plan: JSONPathPlan) throws -> JSONOperationReport<[JSONPathMatch]> {
            // One root admission and one immutable plan admission. Borrowed value
            // payloads do not become a second graph; every occurrence/path is charged.
            try admit(plan)
            try JSONAdmission.value(root, meter: &meter)
            try meter.retain(JSONLogicalWeights.node)
            var rootPath: [UInt8] = []
            try append(36, to: &rootPath)
            var current = [Node(value: root, location: [], path: rootPath, componentBytes: 0)]
            rootPath = [] // transfer root path ownership
            for segment in plan.segments {
                try work()
                var next: [Node] = []
                for node in current {
                    try work()
                    if segment.descendant { try descendants(segment, from: node, output: &next) }
                    else { try apply(segment, to: node, output: &next) }
                }
                // The old and new lists were simultaneously charged during staging.
                while let retired = current.popLast() { try meter.release(retired.weight); try work() }
                current = next
            }
            var matches: [JSONPathMatch] = []
            for node in current {
                try work()
                let size = UInt64(node.path.count)
                try meter.charge(.outputBytes, size)
                try meter.retain(JSONLogicalWeights.node)
                try meter.retain(size)
                for _ in node.path { try work() }
                try meter.checkpoint()
                matches.append(.init(value: node.value, location: node.location,
                                     normalizedPath: String(decoding: node.path, as: UTF8.self)))
            }
            // Result location storage is transferred; only prior node slots and
            // byte buffers are retired. Result aliases keep the original values.
            while let retired = current.popLast() {
                try work(); try meter.release(JSONLogicalWeights.node + UInt64(retired.path.count))
            }
            try meter.checkpoint()
            return .init(result: matches, statistics: meter.statistics())
        }
    }
}
