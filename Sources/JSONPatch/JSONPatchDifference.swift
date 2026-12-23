// SPDX-License-Identifier: Apache-2.0
// RFC 6902 facade over the shared bounded structural difference in JSON.
import JSON

extension JSONPatch {
    package init(admitted operations: [JSONPatchOperation]) { self.operations = operations }

    /// The operations as an RFC 6902 JSON array.
    package func json(meter: inout JSONWorkMeter) throws -> JSON {
        var values: [JSON] = []
        for operation in operations {
            try meter.work()
            var members: [JSONMember] = []
            func add(_ key: JSONKey, _ value: JSON, meter: inout JSONWorkMeter) throws {
                try meter.retain(JSONLogicalWeights.member); members.append(JSONMember(key, value: value))
            }
            let name = switch operation {
            case .add: "add"; case .remove: "remove"; case .replace: "replace"
            case .move: "move"; case .copy: "copy"; case .test: "test"
            }
            try add("op", .string(name), meter: &meter)
            switch operation {
            case .move(let from, _), .copy(let from, _): try add("from", .string(from.encodedString(meter: &meter)), meter: &meter)
            default: break
            }
            try add("path", .string(operation.path.encodedString(meter: &meter)), meter: &meter)
            switch operation {
            case .add(_, let value), .replace(_, let value), .test(_, let value): try add("value", value, meter: &meter)
            default: break
            }
            try meter.retain(JSONLogicalWeights.arraySlot)
            values.append(.object(try JSONObject.indexed(admitted: members, meter: &meter)))
        }
        return .array(values)
    }

    /// Computes a patch that turns `source` into `target` when applied to `source`.
    ///
    /// The difference is structural and deterministic, not a minimal edit script:
    ///
    /// - Equal values, using the exact model's equality (decimal value, decoded
    ///   scalars, order-independent objects), produce no operation. `1.0` and `1`
    ///   are equal, so neither is replaced by the other.
    /// - Object members are compared by exact key, in source order: members only in
    ///   `source` are removed and shared members are compared recursively. Members
    ///   only in `target` are then added in `target` order. A changed member order
    ///   alone produces no operation, because object equality ignores order.
    /// - Arrays keep their longest equal prefix and suffix. The remaining elements
    ///   are compared pairwise by position; surplus `source` elements are removed
    ///   from the highest index down, and surplus `target` elements are added in order.
    ///   Elements are never moved or copied, so an inserted element at the front
    ///   of a long array can produce many operations. For arrays of records with an
    ///   identifier, use ``difference(from:to:matching:options:)``.
    /// - Values of different kinds, and unequal scalars, are replaced. A root
    ///   change replaces the root through the empty Pointer.
    ///
    /// The result contains no `test`, `move` or `copy` operations. JSONRendering's
    /// difference view uses the same comparison.
    ///
    /// - Returns: A patch whose application to `source` yields a value equal to `target`.
    /// - Throws: Resource failure for oversized inputs, operation counts or Pointer
    ///   lengths, or cancellation.
    ///
    /// - Parameters:
    ///   - source: The value the patch will be applied to.
    ///   - target: The value the patch must produce.
    ///   - options: Finite limits for admission, comparison and the produced operations.
    public static func difference(from source: JSON, to target: JSON, options: JSONPatchOptions = .init()) throws(JSONFailure) -> JSONPatch {
        try JSONFailure.typed {
            try differenceReport(from: source, to: target, options: options).result
        }
    }
    /// Computes the structural difference with cumulative work accounting.
    ///
    /// See ``difference(from:to:options:)`` for the semantics.
    ///
    /// - Returns: The patch and the charged counts of the single invocation ledger.
    /// - Throws: Resource failure for oversized inputs, operation counts or Pointer
    ///   lengths, or cancellation.
    ///
    /// - Parameters:
    ///   - source: The value the patch will be applied to.
    ///   - target: The value the patch must produce.
    ///   - options: Finite limits for admission, comparison and the produced operations.
    ///   - statistics: Receives the charged counts when the operation succeeds; unchanged on failure.
    public static func difference(from source: JSON, to target: JSON, options: JSONPatchOptions = .init(), statistics: inout JSONOperationStatistics) throws(JSONFailure) -> JSONPatch {
        try JSONFailure.typed {
            let report = try Self.differenceReport(from: source, to: target, options: options)
            statistics = report.statistics
            return report.result
        }
    }
    /// Computes a patch that turns `source` into `target`, choosing how array elements correspond.
    ///
    /// With ``JSONArrayMatching/key(_:)``, records keep their identity: a changed record
    /// is edited in place, and reordered, removed and inserted records produce `move`,
    /// `remove` and `add` operations. The number of moves is the smallest possible.
    /// Within one array the patch edits matched records first, then removes from the
    /// highest index down, then moves, then adds in ascending order.
    ///
    /// ```swift
    /// let patch = try JSONPatch.difference(from: before, to: after, matching: .key("id"))
    /// ```
    ///
    /// Everything else follows ``difference(from:to:options:)``, which is the same as
    /// matching by ``JSONArrayMatching/position``.
    ///
    /// - Returns: A patch whose application to `source` yields a value equal to `target`.
    /// - Throws: Resource failure for oversized inputs, operation counts or Pointer
    ///   lengths, or cancellation.
    ///
    /// - Parameters:
    ///   - source: The value the patch will be applied to.
    ///   - target: The value the patch must produce.
    ///   - matching: How elements of two arrays correspond, at every depth.
    ///   - options: Finite limits for admission, comparison and the produced operations.
    public static func difference(from source: JSON, to target: JSON, matching: JSONArrayMatching, options: JSONPatchOptions = .init()) throws(JSONFailure) -> JSONPatch {
        try JSONFailure.typed {
            try differenceReport(from: source, to: target, matching: matching, options: options).result
        }
    }
    /// Computes a patch with a chosen array matching and cumulative work accounting.
    ///
    /// See ``difference(from:to:matching:options:)`` for the semantics.
    ///
    /// - Returns: A patch whose application to `source` yields a value equal to `target`.
    /// - Throws: Resource failure for oversized inputs, operation counts or Pointer
    ///   lengths, or cancellation.
    ///
    /// - Parameters:
    ///   - source: The value the patch will be applied to.
    ///   - target: The value the patch must produce.
    ///   - matching: How elements of two arrays correspond, at every depth.
    ///   - options: Finite limits for admission, comparison and the produced operations.
    ///   - statistics: Receives the charged counts when the operation succeeds; unchanged on failure.
    public static func difference(from source: JSON, to target: JSON, matching: JSONArrayMatching, options: JSONPatchOptions = .init(), statistics: inout JSONOperationStatistics) throws(JSONFailure) -> JSONPatch {
        try JSONFailure.typed {
            let report = try Self.differenceReport(from: source, to: target, matching: matching, options: options)
            statistics = report.statistics
            return report.result
        }
    }
    /// Computes the structural difference with cumulative work accounting.
    ///
    /// See ``difference(from:to:options:)`` for the semantics.
    ///
    /// - Returns: The patch and the charged counts of the single invocation ledger.
    /// - Throws: Resource failure for oversized inputs, operation counts or Pointer
    ///   lengths, or cancellation.
    ///
    /// - Parameters:
    ///   - source: The value the patch will be applied to.
    ///   - target: The value the patch must produce.
    ///   - matching: How elements of two arrays correspond.
    ///   - options: Finite limits for admission, comparison and the produced operations.
    package static func differenceReport(from source: JSON, to target: JSON, matching: JSONArrayMatching = .position, options: JSONPatchOptions = .init()) throws -> JSONOperationReport<JSONPatch> {
        var meter = try JSONWorkMeter(limits: options.limits, domain: .patch)
        let patch = try difference(from: source, to: target, matching: matching, meter: &meter)
        return .init(result: patch, statistics: meter.statistics())
    }
    package static func difference(from source: JSON, to target: JSON, matching: JSONArrayMatching = .position, meter: inout JSONWorkMeter) throws -> JSONPatch {
        try JSONAdmission.value(source, meter: &meter)
        try meter.resetValueBounds(); try JSONAdmission.value(target, meter: &meter)
        if let key = matching.key { try meter.require(.keyBytes, UInt64(key.string.utf8.count)) }
        var operations: [JSONPatchOperation] = []
        for operation in try JSONDifferenceWalker.operations(from: source, to: target, matchKey: matching.key, meter: &meter) {
            try meter.work()
            let path = try JSONPointer.decodedTokens(operation.path, meter: &meter)
            switch operation.kind {
            case .add: operations.append(.add(path: path, value: operation.value ?? .null))
            case .remove: operations.append(.remove(path: path))
            case .replace: operations.append(.replace(path: path, value: operation.value ?? .null))
            case .move: operations.append(.move(from: try JSONPointer.decodedTokens(operation.from ?? [], meter: &meter), path: path))
            }
        }
        return JSONPatch(admitted: operations)
    }
}
