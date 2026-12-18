// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONPatch
import Testing

private func dxbPatchFailure<T>(_ body: () throws -> T) throws -> JSONFailure? {
    do { _ = try body(); return nil }
    catch let failure as JSONFailure { return failure }
}

@Test func dxbPatchReportPreservesLegacyReferenceAndRootState() throws {
    let path = try JSONPointer(parsing: "")
    let remove = try JSONPatch(operations: [.remove(path: path)])
    let old = remove.applyingReport
    let actual = try remove.applyingDocumentReport(to: .null)
    let prior = try old(.document(.null), .init())
    #expect(actual.result == .removed && actual.statistics == prior.statistics)
    let empty = try JSONPatch(operations: [])
    #expect(try empty.applyingDocumentReport(to: .null).result == .document(.null))
    #expect(try empty.applyingReport(to: .removed).result == .removed)
    let replace = try JSONPatch(operations: [.replace(path: path, value: .null)])
    #expect(try replace.applyingDocumentReport(to: 1).result == .document(.null))
}

@Test func dxbPatchReportPreservesStageAdmissionAndFailures() throws {
    let root: JSON = .array([1,2])
    let path = try JSONPointer(parsing: "/0")
    let patch = try JSONPatch(operations: [.replace(path: path, value: 3), .test(path: path, value: 3)])
    let full = try patch.applyingDocumentReport(to: root)
    let baseline = try patch.applyingReport(to: .document(root))
    #expect(full.result == .document(.array([3,2])) && full.statistics == baseline.statistics)
    #expect(try patch.applying(to: root) == full.result)
    for (metric, amount) in [(JSONResourceMetric.operations, full.statistics[.operations]),
                             (.workUnits, full.statistics[.workUnits]),
                             (.patchWorkUnits, full.statistics[.patchWorkUnits]),
                             (.retainedBytes, full.statistics.peakLogicalRetainedBytes)] {
        #expect(amount > 0)
        var limits = JSONLimits.balanced; limits[metric] = amount
        #expect(try patch.applyingDocumentReport(to: root, options: .init(limits: limits)).statistics == full.statistics)
        limits[metric] -= 1
        let options = JSONPatchOptions(limits: limits)
        let failure = try dxbPatchFailure { try patch.applyingReport(to: .document(root), options: options) }
        #expect(failure?.resource?.metric == metric)
        #expect(try dxbPatchFailure { try patch.applyingDocumentReport(to: root, options: options) } == failure)
    }
    let bad = try JSONPatch(operations: [.test(path: path, value: 0)])
    let failure = try dxbPatchFailure { try bad.applyingReport(to: .document(root)) }
    #expect(failure != nil)
    #expect(try dxbPatchFailure { try bad.applyingDocumentReport(to: root) } == failure)
}

@Test func dxbSharedPatchCancellationAndIndependentReuse() async throws {
    let patch = try JSONPatch(operations: [.remove(path: JSONPointer(parsing: "/0"))])
    let root: JSON = .array([1,2])
    let expected = try patch.applyingDocumentReport(to: root)
    let cancelled = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        #expect(throws: CancellationError.self) { try patch.applyingDocumentReport(to: root) }
    }
    await cancelled.value
    try await withThrowingTaskGroup(of: Bool.self) { group in
        for _ in 0..<4 {
            group.addTask {
                let actual = try patch.applyingDocumentReport(to: root)
                return actual.result == expected.result && actual.statistics == expected.statistics
            }
        }
        for try await same in group { #expect(same) }
    }
}
