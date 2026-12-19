// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONRegexRuntime

/// One selected occurrence in the supplied immutable JSON root.
/// Repeated selectors can return the same location more than once.
public struct JSONPathMatch: Sendable {
    /// The unchanged exact JSON value at this occurrence.
    public let value: JSON
    /// The root-relative typed location; numeric object keys remain keys.
    public let location: [JSONLocationComponent]
    /// The RFC 9535 normalized path for this occurrence in the supplied root.
    public let normalizedPath: String
}

extension JSONPathEvaluator {
    package static func evaluate(_ root: JSON, using plan: JSONPathPlan,
                                 limits: JSONLimits = .balanced,
                                 evaluationCheckpointObserver: (@Sendable (UInt64) -> Void)? = nil)
        throws -> JSONOperationReport<[JSONPathMatch]> {
        try JSONFailure.checkCancellation()
        try limits.validate()
        let meter = try JSONWorkMeter(limits: limits, domain: .core)
        var invocation = Invocation(meter: meter)
        let matches = try invocation.evaluate(root, plan: plan, evaluationCheckpointObserver: evaluationCheckpointObserver)
        return .init(result: matches, statistics: invocation.meter.statistics())
    }

    // Package-only CLI composition: the root is already admitted and owned by
    // the strict document reader. Keep the existing evaluation-time plan checks;
    // their conservative logical reservations are additional to the compiler's.
    // No fresh meter, root re-admission, parser or query compiler invocation.
    package static func evaluateAccounted(_ root: JSON, using plan: JSONPathPlan,
                                          meter: inout JSONWorkMeter) throws -> [JSONPathMatch] {
        var invocation = Invocation(meter: consume meter)
        let matches: [JSONPathMatch]
        do { matches = try invocation.evaluate(root, plan: plan, evaluationCheckpointObserver: nil, rootAlreadyAdmitted: true) }
        catch { invocation.meter.recordFailure(error); meter = invocation.takeMeter(); throw error }
        meter = invocation.takeMeter()
        return matches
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
        var activeFrames: UInt64 = 0
        consuming func takeMeter() -> JSONWorkMeter { consume meter }

        mutating func enterFrame() throws {
            let next = try meter.adding(.evaluationFrames, activeFrames, 1)
            try meter.require(.evaluationFrames, next)
            try meter.retain(JSONLogicalWeights.frame)
            activeFrames = next
        }

        mutating func leaveFrame() throws {
            activeFrames -= 1
            try meter.release(JSONLogicalWeights.frame)
        }

        mutating func work() throws { try meter.work(subsystem: .evaluationWorkUnits) }

        mutating func retainPlan(_ bytes: UInt64) throws {
            try meter.charge(.compiledPlanBytes, bytes)
            try meter.retain(bytes)
        }

        mutating func admit(_ plan: JSONPathPlan) throws {
            try retainPlan(JSONLogicalWeights.frame)
            try admitSegments(plan.segments)
        }

        mutating func admitSegments(_ segments: [JSONPathSegment]) throws {
            for segment in segments {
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
                    } else if case .filter(let predicate) = selector {
                        try admitPredicate(predicate)
                    }
                }
            }
        }

        mutating func admitQuery(_ query: JSONPathQuery) throws {
            try work(); try enterFrame(); try retainPlan(JSONLogicalWeights.node)
            try admitSegments(query.segments)
            try leaveFrame()
        }

        mutating func admitOperand(_ operand: JSONPathOperand) throws {
            try work(); try enterFrame()
            switch operand {
            case .query(let query): try admitQuery(query)
            case .literal(let value):
                try retainPlan(JSONLogicalWeights.node)
                try JSONAdmission.value(value, meter: &meter)
                switch value {
                case .string(let text):
                    for _ in text.utf8 { try work(); try retainPlan(1) }
                case .number(let number):
                    if let lexeme = number.originalLexeme {
                        // Match compiler's conservative plan reservation, while
                        // re-admitting the actual immutable payload and its limits.
                        for _ in lexeme.utf8 { try work(); try retainPlan(2) }
                    } else {
                        for _ in number.components.digits { try work(); try retainPlan(1) }
                    }
                default: break
                }
            case .length(let argument):
                try retainPlan(JSONLogicalWeights.node); try admitOperand(argument)
            case .count(let query), .singleValue(let query):
                try retainPlan(JSONLogicalWeights.node); try admitQuery(query)
            }
            try leaveFrame()
        }

        mutating func admitPredicate(_ expression: JSONPathPredicate) throws {
            try work(); try enterFrame(); try retainPlan(JSONLogicalWeights.node)
            switch expression {
            case .exists(let query): try admitQuery(query)
            case .compare(let left, _, let right), .regex(let left, let right, _):
                try admitOperand(left); try admitOperand(right)
            case .not(let expression): try admitPredicate(expression)
            case .all(let terms), .any(let terms):
                for term in terms {
                    try retainPlan(JSONLogicalWeights.frame); try admitPredicate(term)
                }
            }
            try leaveFrame()
        }

        // Each embedded query owns a frame for the whole selection and cleanup.
        // Its start is local; root is always the original document. Nested
        // predicates receive their candidate by value, so returning from a
        // nested query cannot change the enclosing predicate's current node.
        // Query results are occurrence lists, not sets. Only the count and
        // first borrowed value survive this internal selection's lifetime.
        mutating func queryResult(_ query: JSONPathQuery, current: JSON, root: JSON) throws -> (Int, JSON?) {
            try work(); try enterFrame()
            var nodes = try select(query.root ? root : current, segments: query.segments, root: root)
            let result = (nodes.count, nodes.first?.value)
            while let node = nodes.popLast() { try work(); try meter.release(node.weight) }
            try leaveFrame()
            return result
        }

        // Optional.none is Nothing, never JSON.null. A result of a scalar
        // function uses bounded fixed scratch reserved by its comparison.
        mutating func countValue(_ count: Int) throws -> JSON {
            let number = JSONNumber(integer: count)
            let parts = number.components
            try meter.require(.numberDigits, UInt64(parts.digits.count))
            try meter.require(.absoluteExponent, parts.exponent.magnitude)
            try meter.work(UInt64(parts.digits.count), subsystem: .numericWorkUnits)
            return .number(number)
        }

        mutating func value(_ operand: JSONPathOperand, current: JSON, root: JSON) throws -> JSON? {
            try work(); try enterFrame()
            let result: JSON?
            switch operand {
            case .literal(let value): result = value
            case .query(let query), .singleValue(let query):
                let selected = try queryResult(query, current: current, root: root)
                result = selected.0 == 1 ? selected.1 : nil
            case .count(let query):
                let selected = try queryResult(query, current: current, root: root)
                result = try countValue(selected.0)
            case .length(let argument):
                switch try value(argument, current: current, root: root) {
                case .some(.string(let text)):
                    var count = 0
                    for _ in text.unicodeScalars { try work(); count += 1 }
                    result = try countValue(count)
                case .some(.array(let array)): result = try countValue(array.count)
                case .some(.object(let object)): result = try countValue(object.count)
                default: result = nil
                }
            }
            try leaveFrame()
            return result
        }

        mutating func equal(_ left: JSON?, _ right: JSON?) throws -> Bool {
            switch (left, right) {
            case (nil, nil): return true
            case (.some(let l), .some(let r)): return try JSONComparison.equals(l, r, meter: &meter)
            default: return false
            }
        }

        mutating func less(_ left: JSON?, _ right: JSON?) throws -> Bool {
            switch (left, right) {
            case (.some(.number(let l)), .some(.number(let r))):
                return try l.compare(to: r, meter: &meter) == .orderedAscending
            case (.some(.string(let l)), .some(.string(let r))):
                // Valid UTF-8 byte order is Unicode scalar lexicographic order.
                var a = l.utf8.makeIterator(), b = r.utf8.makeIterator()
                while true {
                    try work()
                    let x = a.next(), y = b.next()
                    if let x, let y { if x != y { return x < y } }
                    else { return x == nil && y != nil }
                }
            default: return false
            }
        }

        mutating func predicate(_ expression: JSONPathPredicate, current: JSON, root: JSON) throws -> Bool {
            try work(); try enterFrame()
            let result = try predicateBody(expression, current: current, root: root)
            try leaveFrame()
            return result
        }

        mutating func predicateBody(_ expression: JSONPathPredicate, current: JSON, root: JSON) throws -> Bool {
            switch expression {
            case .exists(let query): return try queryResult(query, current: current, root: root).0 != 0
            case .not(let inner): return try !predicate(inner, current: current, root: root)
            case .all(let terms):
                for term in terms { if try !predicate(term, current: current, root: root) { return false } }
                return true
            case .any(let terms):
                for term in terms { if try predicate(term, current: current, root: root) { return true } }
                return false
            case .regex(let subject, let pattern, let entire):
                try meter.retain(128) // same bounded scalar operand scratch as comparisons
                let left = try value(subject, current: current, root: root)
                let right = try value(pattern, current: current, root: root)
                let result: Bool
                if case .some(.string(let text)) = left, case .some(.string(let expression)) = right {
                    result = try RegexCompiler.testIRegexp(expression, subject: text, entire: entire, meter: &meter)
                } else { result = false }
                try meter.release(128)
                return result
            case .compare(let lhs, let op, let rhs):
                // Two constructed machine-integer results, if needed, fit this
                // conservative fixed logical scratch reservation.
                try meter.retain(128)
                let l = try value(lhs, current: current, root: root)
                let r = try value(rhs, current: current, root: root)
                let result: Bool
                switch op {
                case .equal: result = try equal(l, r)
                case .notEqual: result = try !equal(l, r)
                case .less: result = try less(l, r)
                case .greater: result = try less(r, l)
                case .lessEqual: result = try equal(l, r) || less(l, r)
                case .greaterEqual: result = try equal(l, r) || less(r, l)
                }
                try meter.release(128)
                return result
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
        /// Appends a run with bulk charges. Near a ceiling it falls back to byte-wise
        /// appends, so a failure reports the same byte and attempted size.
        mutating func append<C: Collection<UInt8>>(contentsOf run: C, to path: inout [UInt8]) throws {
            let count = UInt64(run.count), end = UInt64(path.count) + count
            guard count > 0 else { return }
            let retained = meter.used(.retainedBytes)
            if end <= meter.limits[.pointerBytes], end <= meter.limits[.stringBytes],
               retained <= meter.limits[.retainedBytes], count <= meter.limits[.retainedBytes] - retained {
                try meter.work(count, subsystem: .evaluationWorkUnits)
                try meter.require(.pointerBytes, end); try meter.require(.stringBytes, end)
                try meter.retain(count)
                path.append(contentsOf: run)
            } else {
                for byte in run { try append(byte, to: &path) }
            }
        }

        func hex(_ nibble: UInt8) -> UInt8 { nibble < 10 ? 48 + nibble : 87 + nibble }

        mutating func child(_ value: JSON, part: JSONLocationComponent, of parent: Node) throws -> Node {
            try work()
            try meter.require(.pointerTokens, UInt64(parent.location.count) + 1)
            try meter.retain(JSONLogicalWeights.node)
            var componentBytes = try meter.adding(.retainedBytes, parent.componentBytes, JSONLogicalWeights.frame)
            try meter.retain(componentBytes)
            // Charged per inherited component; the parent's array is shared, not copied element-wise.
            var location = parent.location
            for _ in parent.location { try work() }
            location.append(part)

            var path: [UInt8] = []
            path.reserveCapacity(parent.path.count + 8)
            try append(contentsOf: parent.path, to: &path)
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
                let utf8 = key.string.utf8, count = UInt64(utf8.count)
                let plain = !utf8.contains { $0 < 32 || $0 == 39 || $0 == 92 }
                let retained = meter.used(.retainedBytes), ceiling = meter.limits[.retainedBytes]
                // Common case: nothing to escape and room for the whole key, charged in bulk.
                if plain, count > 0, componentBytes <= ceiling, count <= ceiling - componentBytes,
                   retained <= ceiling, 2 * count <= ceiling - retained {
                    try meter.work(count, subsystem: .evaluationWorkUnits)
                    componentBytes += count
                    try meter.retain(count)
                    try append(contentsOf: utf8, to: &path)
                } else {
                    for byte in utf8 {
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

        mutating func apply(_ segment: JSONPathSegment, to node: Node, root: JSON, output: inout [Node]) throws {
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
                case (.filter(let expression), _):
                    var index = 0
                    while let (part, value) = childAt(node.value, index) {
                        try work()
                        // This candidate shadows any enclosing current node;
                        // no mutable global binding or parent-current escape.
                        if try predicate(expression, current: value, root: root) {
                            output.append(try child(value, part: part, of: node))
                        }
                        index += 1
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

        mutating func descendants(_ segment: JSONPathSegment, from input: Node, root: JSON, output: inout [Node]) throws {
            try enterFrame()
            var stack = [Frame(node: input, ownsNode: false)]
            try apply(segment, to: input, root: root, output: &output)
            while let top = stack.indices.last {
                try work()
                let frame = stack[top]
                guard let (part, value) = childAt(frame.node.value, frame.nextChild) else {
                    let finished = stack.removeLast()
                    try leaveFrame()
                    if finished.ownsNode { try meter.release(finished.node.weight) }
                    continue
                }
                try enterFrame()
                stack[top].nextChild += 1
                let node = try child(value, part: part, of: frame.node)
                stack.append(Frame(node: node, ownsNode: true))
                try apply(segment, to: node, root: root, output: &output)
            }
        }

        // The same segment engine serves the outer query and embedded filter
        // queries. Embedded queries never create another meter or admit a root.
        mutating func select(_ start: JSON, segments: [JSONPathSegment], root: JSON) throws -> [Node] {
            try meter.retain(JSONLogicalWeights.node)
            var rootPath: [UInt8] = []
            try append(36, to: &rootPath)
            var current = [Node(value: start, location: [], path: rootPath, componentBytes: 0)]
            rootPath = [] // transfer root path ownership
            for segment in segments {
                try work()
                var next: [Node] = []
                for node in current {
                    try work()
                    if segment.descendant { try descendants(segment, from: node, root: root, output: &next) }
                    else { try apply(segment, to: node, root: root, output: &next) }
                }
                // The old and new lists were simultaneously charged during staging.
                while let retired = current.popLast() { try meter.release(retired.weight); try work() }
                current = next
            }
            return current
        }

        mutating func evaluate(_ root: JSON, plan: JSONPathPlan,
                               evaluationCheckpointObserver: (@Sendable (UInt64) -> Void)?,
                               rootAlreadyAdmitted: Bool = false) throws -> [JSONPathMatch] {
            try admit(plan)
            if !rootAlreadyAdmitted { try JSONAdmission.value(root, meter: &meter) }
            // Qualification-only observer: it sees checkpoints after both
            // admissions, on the same invocation ledger. Nil for ordinary use.
            meter.checkpointObserver = evaluationCheckpointObserver
            var current = try select(root, segments: plan.segments, root: root)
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
            return matches
        }
    }
}
