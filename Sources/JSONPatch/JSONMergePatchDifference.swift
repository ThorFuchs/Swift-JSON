// SPDX-License-Identifier: Apache-2.0
// Original bounded generation of RFC 7396 merge patches.
import JSON

extension JSONMergePatch {
    /// Computes a merge patch that turns `source` into `target` when applied to `source`.
    ///
    /// The patch holds only what changed:
    ///
    /// - Members that differ or exist only in `target` carry the new value; two objects
    ///   are compared recursively. Members that exist only in `source` are `null`.
    /// - Arrays, scalars and values of a different kind are replaced whole, because
    ///   RFC 7396 has no edits inside arrays.
    /// - Equal objects give the empty patch `{}`. A `target` that is not an object
    ///   is itself the patch.
    ///
    /// Equality is the exact model's: decimal value, decoded scalars and
    /// order-independent objects.
    ///
    /// A merge patch removes a member by setting it to `null`, so it cannot set a
    /// member to `null`. When `target` needs that, the call fails instead of returning
    /// a patch that would lose the member; use ``JSONPatch/difference(from:to:options:)``
    /// for such documents. A `null` member that `source` already has, and `null`
    /// inside arrays, are fine.
    ///
    /// - Returns: A patch whose application to `source` yields a value equal to `target`.
    /// - Throws: Category `patch` with code `unrepresentableNull` when `target` has a new
    ///   or changed `null` member, resource failure, or cancellation.
    ///
    /// - Parameters:
    ///   - source: The value the patch will be applied to.
    ///   - target: The value the patch must produce.
    ///   - options: Finite limits for admission, comparison and the produced patch.
    public static func difference(from source: JSON, to target: JSON, options: JSONPatchOptions = .init()) throws(JSONFailure) -> JSONMergePatch {
        try JSONFailure.typed {
            try differenceReport(from: source, to: target, options: options).result
        }
    }
    /// Computes a merge patch with cumulative work accounting.
    ///
    /// See ``difference(from:to:options:)`` for the semantics.
    ///
    /// - Returns: A patch whose application to `source` yields a value equal to `target`.
    /// - Throws: Category `patch` with code `unrepresentableNull` when `target` has a new
    ///   or changed `null` member, resource failure, or cancellation.
    ///
    /// - Parameters:
    ///   - source: The value the patch will be applied to.
    ///   - target: The value the patch must produce.
    ///   - options: Finite limits for admission, comparison and the produced patch.
    ///   - statistics: Receives the charged counts when the operation succeeds; unchanged on failure.
    public static func difference(from source: JSON, to target: JSON, options: JSONPatchOptions = .init(), statistics: inout JSONOperationStatistics) throws(JSONFailure) -> JSONMergePatch {
        try JSONFailure.typed {
            let report = try differenceReport(from: source, to: target, options: options)
            statistics = report.statistics
            return report.result
        }
    }
    package static func differenceReport(from source: JSON, to target: JSON, options: JSONPatchOptions = .init()) throws -> JSONOperationReport<JSONMergePatch> {
        var meter = try JSONWorkMeter(limits: options.limits, domain: .patch)
        let patch = try difference(from: source, to: target, meter: &meter)
        return .init(result: patch, statistics: meter.statistics())
    }
    package static func difference(from source: JSON, to target: JSON, meter: inout JSONWorkMeter) throws -> JSONMergePatch {
        try JSONAdmission.value(source, meter: &meter)
        try meter.resetValueBounds(); try JSONAdmission.value(target, meter: &meter)
        guard case .object(let root) = target else { return JSONMergePatch(target) }
        /// One object under construction. Without a source object, `target` is new as a whole.
        struct Frame {
            let source: JSONObject?
            let target: JSONObject
            let key: JSONKey?
            /// Members visited: all of `source`, then all of `target`.
            var position = 0
        }
        try meter.retain(JSONLogicalWeights.frame)
        var stack = [Frame(source: source.objectValue, target: root, key: nil)]
        var patches: [[JSONMember]] = [[]] // One per frame.
        while true {
            try meter.work()
            let top = stack.count - 1, frame = stack[top]
            let shared = frame.source?.count ?? 0
            let key: JSONKey, old: JSON?, new: JSON
            if frame.position < shared, let member = frame.source?[frame.position] {
                stack[top].position += 1
                key = member.key; old = member.value
                guard let value = try frame.target.lookup(key.string, meter: &meter) else {
                    try meter.retain(JSONLogicalWeights.member); patches[top].append(JSONMember(key, value: .null)); continue
                }
                new = value
            } else if frame.position - shared < frame.target.count {
                let member = frame.target[frame.position - shared]
                stack[top].position += 1
                if let source = frame.source, try source.lookup(member.key.string, meter: &meter) != nil { continue }
                key = member.key; old = nil; new = member.value
            } else {
                let members = patches.removeLast()
                stack.removeLast(); try meter.release(JSONLogicalWeights.frame)
                let patch = JSON.object(try JSONObject.indexed(admitted: members, meter: &meter))
                guard let key = frame.key else {
                    try meter.resetValueBounds(); try JSONAdmission.value(patch, meter: &meter)
                    return JSONMergePatch(patch)
                }
                // Two objects without a change between them are equal and need no member.
                if frame.source != nil, members.isEmpty { continue }
                try meter.retain(JSONLogicalWeights.member); patches[top - 1].append(JSONMember(key, value: patch))
                continue
            }
            if case .object(let object) = new {
                try meter.retain(JSONLogicalWeights.frame)
                stack.append(Frame(source: old?.objectValue, target: object, key: key)); patches.append([])
                continue
            }
            if let old, try JSONComparison.equals(old, new, meter: &meter) { continue }
            if new.isNull { throw JSONFailure(.patch, code: .unrepresentableNull) }
            try meter.retain(JSONLogicalWeights.member); patches[top].append(JSONMember(key, value: new))
        }
    }
}
