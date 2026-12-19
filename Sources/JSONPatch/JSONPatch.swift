// SPDX-License-Identifier: Apache-2.0
import JSON
/// A staged RFC 6902 patch over exact values.
///
/// All operations apply to invocation-owned staging. A failure exposes no partial
/// result. Input, payloads and each intermediate result must fit finite limits.
public struct JSONPatch: Sendable {
    /// The ordered admitted RFC 6902 operations.
    public let operations: [JSONPatchOperation]
    /// Admits ordered operations or an RFC 6902 JSON array before application.
    ///
    /// - Throws: Malformed operations, missing fields, Pointer/resource failure or cancellation.
    ///
    /// - Parameters:
    ///   - operations: The ordered RFC 6902 operations.
    ///   - limits: Finite inclusive capacities and work quotas for this call.
    public init(operations: [JSONPatchOperation], limits: JSONLimits = .balanced) throws {
        var meter = try JSONWorkMeter(limits: limits, domain: .patch)
        try meter.require(.operations, UInt64(operations.count))
        for operation in operations { try meter.work(); _ = try JSONPointer.decodedTokens(operation.path.tokens, meter: &meter) }
        self.operations = operations
    }
    /// Admits ordered operations or an RFC 6902 JSON array before application.
    ///
    /// - Throws: Malformed operations, missing fields, Pointer/resource failure or cancellation.
    ///
    /// - Parameters:
    ///   - json: The RFC 6902 operation array.
    ///   - options: The value configuration used by this facade or operation.
    public init(json: JSON, options: JSONPatchOptions = .init()) throws {
        var meter = try JSONWorkMeter(limits: options.limits, domain: .patch)
        try self.init(json: json, meter: &meter)
    }
    package init(json: JSON, meter: inout JSONWorkMeter) throws {
        try JSONAdmission.value(json, meter: &meter)
        guard case .array(let values) = json else { throw JSONFailure(.patch, code: .invalidOperation) }
        try meter.require(.operations, UInt64(values.count))
        var operations: [JSONPatchOperation] = []
        for value in values {
            guard case .object(let object) = value else { throw JSONFailure(.patch, code: .invalidOperation) }
            func text(_ key: String, meter: inout JSONWorkMeter) throws -> String {
                guard let value = try object.lookup(key, meter: &meter), case .string(let string) = value else { throw JSONFailure(.patch, code: .invalidOperation) }
                return string
            }
            func payload(meter: inout JSONWorkMeter) throws -> JSON {
                guard let value = try object.lookup("value", meter: &meter) else { throw JSONFailure(.patch, code: .invalidOperation) }; return value
            }
            let name = try text("op", meter: &meter), path = try JSONPointer.parse(text("path", meter: &meter), meter: &meter)
            let operation: JSONPatchOperation
            switch name {
            case "add": operation = .add(path: path, value: try payload(meter: &meter))
            case "remove": operation = .remove(path: path)
            case "replace": operation = .replace(path: path, value: try payload(meter: &meter))
            case "test": operation = .test(path: path, value: try payload(meter: &meter))
            case "move": operation = .move(from: try JSONPointer.parse(text("from", meter: &meter), meter: &meter), path: path)
            case "copy": operation = .copy(from: try JSONPointer.parse(text("from", meter: &meter), meter: &meter), path: path)
            default: throw JSONFailure(.patch, code: .invalidOperation)
            }
            try meter.retain(JSONLogicalWeights.frame); operations.append(operation)
        }
        self.operations = operations
    }
    package static func checkStaged(_ value: JSON, meter: inout JSONWorkMeter) throws {
        try meter.resetValueBounds(); try JSONAdmission.value(value, meter: &meter)
        // The staged document must stay writable within the output ceiling. Size it
        // exactly without materializing bytes, then charge size and traversal in bulk.
        let footprint = JSONCompactSize.of(value, options: .init(limits: meter.limits))
        try meter.work(footprint.nodes)
        try meter.charge(.outputBytes, footprint.bytes)
    }
    /// Applies the patch to exclusively owned staging and returns only a complete result.
    ///
    /// - Throws: Patch/navigation/test errors, intermediate capacity failure, resource failure or cancellation.
    ///
    /// - Parameters:
    ///   - value: The value supplied by the caller.
    ///   - options: The value configuration used by this facade or operation.
    public func applying(to value: JSON, options: JSONPatchOptions = .init()) throws(JSONFailure) -> JSONPatchResult { try JSONFailure.typed { try applyingReport(to: .document(value), options: options).result } }
    /// Applies the patch to exclusively owned staging and returns only a complete result.
    ///
    /// - Throws: Patch/navigation/test errors, intermediate capacity failure, resource failure or cancellation.
    ///
    /// - Parameters:
    ///   - value: The value supplied by the caller.
    ///   - options: The value configuration used by this facade or operation.
    public func applying(to value: JSONPatchResult, options: JSONPatchOptions = .init()) throws(JSONFailure) -> JSONPatchResult { try JSONFailure.typed { try applyingReport(to: value, options: options).result } }
    /// Applies a patch to a present JSON document, with cumulative stage accounting.
    /// - Parameters:
    ///   - value: The present root, including JSON null.
    ///   - options: The finite patch policy forwarded unchanged.
    ///   - statistics: Receives the charged counts when the operation succeeds; unchanged on failure.
    /// - Returns: The complete result and statistics; root removal remains distinct from null.
    /// - Throws: Patch/navigation/test errors, resource failure or cancellation; no partial result.
    public func applying(to value: JSON, options: JSONPatchOptions = .init(), statistics: inout JSONOperationStatistics) throws(JSONFailure) -> JSONPatchResult {
        try JSONFailure.typed {
            let report = try applyingDocumentReport(to: value, options: options)
            statistics = report.statistics
            return report.result
        }
    }
    /// Applies a patch to a present JSON document, with cumulative stage accounting.
    /// - Parameters:
    ///   - value: The present root, including JSON null.
    ///   - options: The finite patch policy forwarded unchanged.
    /// - Returns: The complete result and statistics; root removal remains distinct from null.
    /// - Throws: Patch/navigation/test errors, resource failure or cancellation; no partial result.
    package func applyingDocumentReport(to value: JSON, options: JSONPatchOptions = .init()) throws -> JSONOperationReport<JSONPatchResult> {
        try applyingReport(to: JSONPatchResult.document(value), options: options)
    }
    /// Applies a patch with cumulative work and intermediate-stage admission.
    ///
    /// - Returns: The complete result and charged counts; no partial result escapes on failure.
    /// - Throws: Patch/navigation/test errors, resource failure or cancellation.
    ///
    /// - Parameters:
    ///   - initial: The initial present or removed document state.
    ///   - options: The value configuration used by this facade or operation.
    ///   - statistics: Receives the charged counts when the operation succeeds; unchanged on failure.
    public func applying(to initial: JSONPatchResult, options: JSONPatchOptions = .init(), statistics: inout JSONOperationStatistics) throws(JSONFailure) -> JSONPatchResult {
        try JSONFailure.typed {
            let report = try applyingReport(to: initial, options: options)
            statistics = report.statistics
            return report.result
        }
    }
    /// Applies a patch with cumulative work and intermediate-stage admission.
    ///
    /// - Returns: The complete result and charged counts; no partial result escapes on failure.
    /// - Throws: Patch/navigation/test errors, resource failure or cancellation.
    ///
    /// - Parameters:
    ///   - initial: The initial present or removed document state.
    ///   - options: The value configuration used by this facade or operation.
    package func applyingReport(to initial: JSONPatchResult, options: JSONPatchOptions = .init()) throws -> JSONOperationReport<JSONPatchResult> {
        var meter = try JSONWorkMeter(limits: options.limits, domain: .patch)
        let result = try applying(to: initial, meter: &meter)
        return .init(result: result, statistics: meter.statistics())
    }
    package func applying(to initial: JSONPatchResult, meter: inout JSONWorkMeter) throws -> JSONPatchResult {
        let retainedAtEntry = meter.used(.retainedBytes)
        let options = JSONWritingOptions(limits: meter.limits)
        var staged: JSON?
        // Running footprint of the staged document. Each operation adjusts it along
        // the edited paths only, so a patch costs O(ops x edited paths), not O(ops x document).
        var footprint = JSONValueFootprint()
        if case .document(let value) = initial {
            staged = value; try JSONAdmission.value(value, meter: &meter, owned: true)
            footprint = JSONValueFootprint.of(value, options: options); try meter.work(footprint.nodes)
        }
        /// Applies one structural edit and folds its footprint change into `footprint`.
        func edit(_ current: JSON?, at path: JSONPointer, _ change: JSONEditing.Change, meter: inout JSONWorkMeter) throws -> JSON? {
            let next: JSON?
            if path.tokens.isEmpty {
                switch change { case .add(let v), .replace(let v): next = v; case .remove: next = nil }
            } else {
                guard let current else { throw JSONFailure(.patch, code: .missingTarget) }
                next = try JSONEditing.edit(current, at: path, change: change, meter: &meter)
            }
            let before = try Self.pathFootprint(current, path, change, after: false, options: options, meter: &meter)
            let after = try Self.pathFootprint(next, path, change, after: true, options: options, meter: &meter)
            footprint = footprint &+ after &- before
            return next
        }
        for operation in operations {
            do {
            try meter.charge(.operations); try meter.work()
            let path = try JSONPointer.decodedTokens(operation.path.tokens, meter: &meter)
            let depth = UInt64(path.tokens.count)
            switch operation {
            case .add(_, let value):
                try meter.resetValueBounds(); try JSONAdmission.value(value, meter: &meter, owned: true, depth: depth)
                staged = try edit(staged, at: path, .add(value), meter: &meter)
            case .remove, .replace:
                guard staged != nil else { throw JSONFailure(.patch, code: .missingTarget) }
                if case .replace(_, let value) = operation {
                    try meter.resetValueBounds(); try JSONAdmission.value(value, meter: &meter, owned: true, depth: depth)
                    staged = try edit(staged, at: path, .replace(value), meter: &meter)
                } else { staged = try edit(staged, at: path, .remove, meter: &meter) }
            case .test(_, let expected):
                guard let current = staged else { throw JSONFailure(.patch, code: .missingTarget) }
                let selected = try path.resolve(in: current, meter: &meter)
                try JSONAdmission.value(expected, meter: &meter)
                guard try JSONComparison.equals(selected, expected, meter: &meter) else { throw JSONFailure(.patch, code: .failedTest) }
            case .move(let source, _), .copy(let source, _):
                guard let current = staged else { throw JSONFailure(.patch, code: .missingTarget) }
                let source = try JSONPointer.decodedTokens(source.tokens, meter: &meter)
                let selected = try source.resolve(in: current, meter: &meter)
                if case .move = operation {
                    var prefix = source.tokens.count < path.tokens.count
                    if prefix {
                        for (a, b) in zip(source.tokens, path.tokens) {
                            if try !JSONComparison.textEquals(a.string, b.string, meter: &meter) { prefix = false; break }
                        }
                    }
                    guard !prefix else { throw JSONFailure(.patch, code: .invalidOperation) }
                    var identical = source.tokens.count == path.tokens.count
                    if identical {
                        for (a, b) in zip(source.tokens, path.tokens) {
                            if try !JSONComparison.textEquals(a.string, b.string, meter: &meter) { identical = false; break }
                        }
                    }
                    if identical {
                        // The selected value and path already exist; no staged graph changes.
                        try Self.rebase(staged, footprint, retainedAtEntry: retainedAtEntry, meter: &meter)
                        continue
                    }
                    staged = try edit(current, at: source, .remove, meter: &meter)
                }
                try meter.resetValueBounds(); try JSONAdmission.value(selected, meter: &meter, owned: true, depth: depth)
                staged = try edit(staged, at: path, .add(selected), meter: &meter)
            }
            }
            // Operation-local Pointer, comparison and replaced ancestor state is gone.
            // Rebase onto the staged value; lifetime work/admissions are not refunded.
            try Self.rebase(staged, footprint, retainedAtEntry: retainedAtEntry, meter: &meter)
        }
        let result: JSONPatchResult = staged.map { .document($0) } ?? .removed
        return result
    }
    /// Re-charges the staged document's value bounds and ownership from its footprint:
    /// node and aggregate-text capacity, compact output size and retained bytes.
    private static func rebase(_ staged: JSON?, _ footprint: JSONValueFootprint, retainedAtEntry: UInt64, meter: inout JSONWorkMeter) throws {
        try meter.release(meter.used(.retainedBytes) - retainedAtEntry)
        guard let staged else { return }
        #if DEBUG
        assert(footprint == JSONValueFootprint.of(staged, options: .init(limits: meter.limits)), "incremental Patch footprint drifted")
        #endif
        try meter.resetValueBounds()
        try meter.charge(.nodes, footprint.nodes)
        try meter.charge(.aggregateTextBytes, footprint.textBytes)
        try meter.charge(.outputBytes, footprint.outputBytes)
        try meter.retain(footprint.ownedBytes)
    }
    /// Footprint of everything an edit at `path` can change in `root`: each container
    /// on the path (own contribution only) plus the edited member's subtree when it is
    /// part of this side of the edit. Array insertions and removals shift siblings
    /// without changing them, so only the inserted or removed element counts.
    private static func pathFootprint(_ root: JSON?, _ path: JSONPointer, _ change: JSONEditing.Change, after: Bool, options: JSONWritingOptions, meter: inout JSONWorkMeter) throws -> JSONValueFootprint {
        var result = JSONValueFootprint()
        guard var node = root else { return result }
        guard let last = path.tokens.last else {
            result = JSONValueFootprint.of(node, options: options); try meter.work(result.nodes); return result
        }
        for token in path.tokens.dropLast() {
            try meter.work(); result.addLocal(node, options: options)
            switch node {
            case .object(let object):
                guard let child = try object.lookup(token.string, meter: &meter) else { throw JSONFailure(.pointer, code: .missingTarget) }
                node = child
            case .array(let array): node = array[try JSONPointer.arrayIndex(token.string, count: array.count, allowEnd: false, meter: &meter)]
            default: throw JSONFailure(.typeMismatch, code: .wrongKind)
            }
        }
        try meter.work(); result.addLocal(node, options: options)
        let target: JSON?
        switch node {
        case .object(let object): target = try object.lookup(last.string, meter: &meter)
        case .array(let array):
            let present: Bool
            switch change { case .add: present = after; case .remove: present = !after; case .replace: present = true }
            if !present { target = nil }
            else if last.string == "-" { target = array.last } // appended by `add`
            else { target = array[try JSONPointer.arrayIndex(last.string, count: array.count, allowEnd: false, meter: &meter)] }
        default: throw JSONFailure(.typeMismatch, code: .wrongKind)
        }
        if let target {
            let subtree = JSONValueFootprint.of(target, options: options)
            try meter.work(subtree.nodes); result = result &+ subtree
        }
        return result
    }
}
