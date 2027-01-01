// SPDX-License-Identifier: Apache-2.0
package enum JSONAdmission {
    package static func text(_ text: String, key: Bool = false, meter: inout JSONWorkMeter, owned: Bool = false) throws {
        // One bulk charge per text: native UTF-8 count is O(1).
        let count = UInt64(text.utf8.count)
        try meter.require(key ? .keyBytes : .stringBytes, count)
        try meter.work(count)
        try meter.charge(.aggregateTextBytes, count)
        if owned { try meter.retain(count) }
    }
    package static func value(_ value: JSON, meter: inout JSONWorkMeter, owned: Bool = false, depth: UInt64 = 0) throws {
        // A scalar needs no traversal stack; the charges are the loop's for one node.
        switch value {
        case .array, .object: break
        default:
            try meter.retain(JSONLogicalWeights.frame); try meter.release(JSONLogicalWeights.frame)
            try scalar(value, meter: &meter, owned: owned); return
        }
        var stack: [(JSON, UInt64)] = []
        try meter.retain(JSONLogicalWeights.frame); stack.append((value, depth))
        while let (value, parentDepth) = stack.popLast() {
            try meter.release(JSONLogicalWeights.frame)
            switch value {
            case .null, .boolean, .string, .number: try scalar(value, meter: &meter, owned: owned)
            case .array(let values):
                try meter.work(); try meter.charge(.nodes)
                if owned { try meter.retain(JSONLogicalWeights.node) }
                let containerDepth = try meter.adding(.maxDepth, parentDepth, 1)
                try meter.require(.arrayItems, UInt64(values.count))
                // Scalar elements need no traversal frame: admit them in order, in place.
                if values.allSatisfy(\.isAdmissionScalar) {
                    for value in values {
                        try meter.work()
                        if owned { try meter.retain(JSONLogicalWeights.arraySlot) }
                        try scalar(value, meter: &meter, owned: owned)
                    }
                    continue
                }
                for value in values.reversed() {
                    try meter.work(); try meter.retain(JSONLogicalWeights.frame)
                    if owned { try meter.retain(JSONLogicalWeights.arraySlot) }
                    stack.append((value, containerDepth))
                }
            case .object(let object):
                try meter.work(); try meter.charge(.nodes)
                if owned { try meter.retain(JSONLogicalWeights.node) }
                let containerDepth = try meter.adding(.maxDepth, parentDepth, 1)
                try meter.require(.objectMembers, UInt64(object.count))
                if owned { try meter.retain(object.exactIndex.retainedBytes) }
                for member in object.reversed() {
                    try text(member.key.string, key: true, meter: &meter, owned: owned)
                    try meter.work(); try meter.retain(JSONLogicalWeights.frame)
                    if owned { try meter.retain(JSONLogicalWeights.member) }
                    stack.append((member.value, containerDepth))
                }
            }
        }
    }
    /// Admit already finished scalar-array storage without allocating a [JSON].
    /// These are the same charges, in the same order, as the scalar-array branch
    /// above (including its initial traversal frame and per-element ownership).
    package static func scalarArray(count: Int, element: (Int) -> JSON, meter: inout JSONWorkMeter,
                                    owned: Bool = false, depth: UInt64 = 0) throws {
        try meter.retain(JSONLogicalWeights.frame); try meter.release(JSONLogicalWeights.frame)
        try meter.work(); try meter.charge(.nodes)
        if owned { try meter.retain(JSONLogicalWeights.node) }
        _ = try meter.adding(.maxDepth, depth, 1)
        try meter.require(.arrayItems, UInt64(count))
        for index in 0..<count {
            try meter.work()
            if owned { try meter.retain(JSONLogicalWeights.arraySlot) }
            try scalar(element(index), meter: &meter, owned: owned)
        }
    }
    private static func scalar(_ value: JSON, meter: inout JSONWorkMeter, owned: Bool) throws {
        try meter.work(); try meter.charge(.nodes)
        if owned { try meter.retain(JSONLogicalWeights.node) }
        switch value {
        case .string(let string): try text(string, meter: &meter, owned: owned)
        case .number(let number):
            let digits = UInt64(number.coefficientDigitCount)
            try meter.require(.numberDigits, digits)
            try meter.require(.absoluteExponent, number.normalizedExponent.magnitude)
            try meter.work(digits, subsystem: .numericWorkUnits); if owned { try meter.retain(digits) }
            if let lexeme = number.originalLexeme {
                let bytes = UInt64(lexeme.utf8.count)
                try meter.require(.numberTokenBytes, bytes)
                try meter.work(bytes, subsystem: .numericWorkUnits)
                if owned { try meter.retain(bytes) }
            }
        default: break
        }
    }
}

/// Explicitly budgeted deep equality for untrusted exact JSON values.
public enum JSONComparison {
    /// Compares admitted values with cumulative traversal, text and numeric budgets.
    ///
    /// Object order is ignored; string/key scalars and decimal mathematics are exact.
    /// - Returns: Semantic equality.
    /// - Throws: Resource or configuration failure, or cancellation.
    ///
    /// - Parameters:
    ///   - lhs: The left value.
    ///   - rhs: The right value.
    ///   - limits: Finite inclusive capacities and work quotas for this call.
    public static func equals(_ lhs: JSON, _ rhs: JSON, limits: JSONLimits = .balanced) throws -> Bool {
        var meter = try JSONWorkMeter(limits: limits, domain: .core)
        try JSONAdmission.value(lhs, meter: &meter)
        try JSONAdmission.value(rhs, meter: &meter)
        return try equals(lhs, rhs, meter: &meter)
    }
    package static func textEquals(_ lhs: String, _ rhs: String, meter: inout JSONWorkMeter) throws -> Bool {
        // Compare in cancellation-quantum chunks: one charge and one bulk compare per
        // chunk, so long comparisons still observe cancellation between chunks.
        let l = lhs.utf8, r = rhs.utf8
        if l.count != r.count { try meter.work(); return false }
        let chunk = Swift.max(1, Int(Swift.min(meter.limits[.cancellationQuantum], UInt64(Int.max))))
        if l.count <= chunk {
            // One chunk: the same charges, compared over contiguous storage.
            if l.count > 0 { try meter.work(UInt64(l.count)) }
            guard JSONKeyBytes.equal(lhs, rhs) else { return false }
            try meter.work(); return true
        }
        var li = l.startIndex, ri = r.startIndex, remaining = l.count
        while remaining > 0 {
            let step = Swift.min(chunk, remaining)
            try meter.work(UInt64(step))
            let le = l.index(li, offsetBy: step), re = r.index(ri, offsetBy: step)
            guard l[li..<le].elementsEqual(r[ri..<re]) else { return false }
            li = le; ri = re; remaining -= step
        }
        try meter.work(); return true
    }
    /// Compares a pair that needs no stack; nil for two arrays or two objects.
    @inline(__always)
    private static func leafEquals(_ a: JSON, _ b: JSON, meter: inout JSONWorkMeter) throws -> Bool? {
        switch (a, b) {
        case (.null, .null): return true
        case (.boolean(let l), .boolean(let r)): return l == r
        case (.number(let l), .number(let r)): return try l.compare(to: r, meter: &meter) == .orderedSame
        case (.string(let l), .string(let r)): return try textEquals(l, r, meter: &meter)
        case (.array, .array), (.object, .object): return nil
        default: return false
        }
    }
    package static func equals(_ lhs: JSON, _ rhs: JSON, meter: inout JSONWorkMeter) throws -> Bool {
        try meter.retain(JSONLogicalWeights.frame)
        // Scalars and mismatched kinds: the same charges as one stack step, without
        // allocating a stack.
        switch (lhs, rhs) {
        case (.array, .array), (.object, .object): break
        default:
            try meter.release(JSONLogicalWeights.frame); try meter.work()
            return try leafEquals(lhs, rhs, meter: &meter) ?? false
        }
        // The stack reserves each container's children before pushing them, so its
        // allocations follow the documents, not the allocator's spare capacity.
        var stack: [(JSON, JSON)] = []
        stack.reserveCapacity(16)
        stack.append((lhs, rhs))
        func run(meter: inout JSONWorkMeter) throws -> Bool {
        while let (a, b) = stack.popLast() {
            try meter.release(JSONLogicalWeights.frame); try meter.work()
            if let leaf = try leafEquals(a, b, meter: &meter) {
                if !leaf { return false }
                continue
            }
            switch (a, b) {
            case (.array(let l), .array(let r)):
                if l.count != r.count { return false }
                reserve(&stack, l.count)
                for index in l.indices {
                    try meter.work(); try meter.retain(JSONLogicalWeights.frame); stack.append((l[index], r[index]))
                }
            case (.object(let l), .object(let r)):
                if l.count != r.count { return false }
                reserve(&stack, l.count)
                for member in l {
                    guard let other = try r.lookup(member.key.string, meter: &meter) else { return false }
                    try meter.work(); try meter.retain(JSONLogicalWeights.frame); stack.append((member.value, other))
                }
            default: return false
            }
        }
        return true
        }
        let result = try run(meter: &meter)
        while stack.popLast() != nil { try meter.release(JSONLogicalWeights.frame); try meter.checkpoint() }
        return result
    }
    /// Grows the stack geometrically to hold `more` elements, independent of the
    /// capacity the allocator happens to round a buffer up to.
    @inline(__always)
    private static func reserve(_ stack: inout [(JSON, JSON)], _ more: Int) {
        let needed = stack.count + more
        if needed > stack.capacity { stack.reserveCapacity(Swift.max(needed, 2 * stack.capacity)) }
    }
}

extension JSON {
    fileprivate var isAdmissionScalar: Bool {
        switch self {
        case .array, .object: false
        default: true
        }
    }
}
