// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSON
import Testing

private func dxcCoreFailure<T>(_ body: () throws -> T) throws -> JSONFailure? {
    do { _ = try body(); return nil }
    catch let failure as JSONFailure { return failure }
}
private struct DXCPrivateError: Error, CustomStringConvertible {
    var description: String { fatalError("Caller descriptions must not be evaluated") }
}

@Test func dxcTypedLocationRoundTripAndScalarIdentity() throws {
    let root = try JSON.parse(#"{"a/b~":[{"0":null}],"é":1,"e\u0301":2}"#)
    let location: [JSONLocationComponent] = [.key("a/b~"), .index(0), .key("0")]
    let pointer = try JSONPointer.fromLocation(location)
    #expect(pointer.string == "/a~1b~0/0/0")
    #expect(try pointer.typedLocation(in: root) == location)
    #expect(try pointer.resolve(in: root) == .null)
    let keyPath: [JSONLocationComponent] = [.key("0")], indexPath: [JSONLocationComponent] = [.index(0)]
    let numeric = try JSONPointer.fromLocation(keyPath)
    #expect(try JSONPointer.fromLocation(indexPath) == numeric)
    #expect(try numeric.typedLocation(in: JSON.parse(#"{"0":null}"#)) == keyPath)
    #expect(try numeric.typedLocation(in: JSON.parse("[null]")) == indexPath)
    let composed = try JSONPointer.fromLocation([.key("é")])
    let decomposed = try JSONPointer.fromLocation([.key("e\u{301}")])
    #expect(composed != decomposed)
    #expect(try composed.resolve(in: root) == 1)
    #expect(try decomposed.resolve(in: root) == 2)
    #expect(try JSONPointer.fromLocation([]).typedLocation(in: .null) == [])
}

@Test func dxcPointerConversionStrictIndicesAndFiniteCaps() throws {
    let array = try JSON.parse("[null]")
    for token in ["", "-", "01", "-1", "1", "18446744073709551616"] {
        let pointer = try JSONPointer(tokens: [token])
        let original = try dxcCoreFailure { try pointer.resolve(in: array) }
        #expect(original != nil)
        #expect(try dxcCoreFailure { try pointer.typedLocation(in: array) } == original)
    }
    #expect(try dxcCoreFailure { try JSONPointer.fromLocation([.index(-1)]) }?.code == .invalidIndex)
    let root = try JSON.parse(#"{"/~":null}"#)
    let path: [JSONLocationComponent] = [.key("/~")]
    let pointer = try JSONPointer.fromLocation(path)
    #expect(pointer.string == "/~1~0")
    for (metric, bound) in [(JSONResourceMetric.pointerBytes, UInt64(5)), (.pointerTokens, 1)] {
        var limits = JSONLimits.balanced; limits[metric] = bound
        #expect(try JSONPointer.fromLocation(path, limits: limits) == pointer)
        #expect(try pointer.typedLocation(in: root, limits: limits) == path)
        limits[metric] -= 1
        #expect(try dxcCoreFailure { try JSONPointer.fromLocation(path, limits: limits) }?.resource?.metric == metric)
        #expect(try dxcCoreFailure { try pointer.typedLocation(in: root, limits: limits) }?.resource?.metric == metric)
    }
    for metric in [JSONResourceMetric.workUnits, .retainedBytes] {
        var limits = JSONLimits.balanced; limits[metric] = 0
        #expect(try dxcCoreFailure { try JSONPointer.fromLocation(path, limits: limits) }?.resource?.metric == metric)
    }
}

@Test func dxcCursorRelativeSelectionUsesSameReadLedger() throws {
    let root = try JSON.parse(#"{"a":[{"0":null}]}"#)
    let expected = try root.readWithReport { cursor in
        var c = try cursor["a"]
        c = try c[0]; c = try c[JSONKey("0")]
        return try c.requiredValue()
    }
    let actual = try root.readWithReport { cursor in
        try cursor["a"].selecting(location: [.index(0), .key("0")]).requiredValue()
    }
    #expect(expected.result == .null && actual.result == expected.result)
    #expect(actual.statistics[.workUnits] == expected.statistics[.workUnits])
    var limits = JSONLimits.balanced; limits[.workUnits] = actual.statistics[.workUnits]
    #expect(try root.readWithReport(limits: limits) { try $0["a"].selecting(location: [.index(0), .key("0")]).requiredValue() }.result == .null)
    limits[.workUnits] -= 1
    #expect(throws: JSONFailure.self) { try root.read(limits: limits) { try $0["a"].selecting(location: [.index(0), .key("0")]).requiredValue() } }
    let escaped = try root.read { try $0.selecting(location: []) }
    #expect(throws: JSONFailure.self) { try escaped.selecting(location: []) }
}

@Test func dxcMappedAccessDiagnosticPreservesFailingPrefix() throws {
    let doc = try JSONParser().parseDocument(Data(#"{"a":[null]}"#.utf8))
    do {
        _ = try doc.read { try $0.selecting(location: [.key("a"), .index(0), .key("bad"), .index(2)]) }
        Issue.record("Expected access failure")
    } catch let error as JSONAccessFailure {
        #expect(error.path == [.key("a"), .index(0), .key("bad")])
        #expect(error.cause.code == .wrongKind)
        let hidden = try error.structuredDiagnostic()
        let shown = try error.structuredDiagnostic(includeLocation: true)
        #expect(hidden.family == "JSONAccessFailure" && hidden.code == "wrongKind")
        #expect(hidden.typedLocation == nil && hidden.sourceLocation == nil)
        #expect(shown.typedLocation == error.path && shown.sourceLocation == error.cause.location)
        #expect(shown.sourceLocation != nil)
        #expect(JSONDiagnostic(error).failure == error.cause)
    }
    do {
        _ = try doc.replacingRoot(doc.root).read { try $0.selecting(location: [.key("a"), .index(-1)]) }
        Issue.record("Expected invalid index")
    } catch let error as JSONAccessFailure {
        let d = try error.structuredDiagnostic(includeLocation: true)
        #expect(d.typedLocation == [.key("a"), .index(-1)])
        #expect(d.sourceLocation == nil && d.code == "invalidIndex")
    }
}

@Test func dxcDiagnosticPrivacyClassificationAndResourceDetails() throws {
    let unknown = try JSONStructuredDiagnostic.classify(DXCPrivateError(), includeLocation: true)
    #expect(unknown.family == "callerError" && unknown.code == "unclassified" && unknown.typedLocation == nil)
    let cancelled = try JSONStructuredDiagnostic.classify(CancellationError())
    #expect(cancelled.family == "CancellationError" && cancelled.category == "cancellation")
    let envelope = try JSONEnvelopeFailure.digestMismatch.structuredDiagnostic()
    #expect(envelope.family == "JSONEnvelopeFailure" && envelope.code == "digestMismatch")
    #expect(JSONDiagnostic(JSONEnvelopeFailure.digestMismatch).kind == .callerError)
    var limits = JSONLimits.balanced; limits[.pointerTokens] = 0
    guard let failure = try dxcCoreFailure({ try JSONPointer.fromLocation([.key("secret")], limits: limits) }) else { Issue.record("Expected quota failure"); return }
    let d = try failure.structuredDiagnostic()
    #expect(d.family == "JSONFailure" && d.category == "resource" && d.code == "limitExceeded")
    #expect(d.resourceMetric == "pointerTokens" && d.resourceDomain == "pointer" && d.resourceLimit == 0 && d.resourceAttemptedUsage == 1 && !d.resourceOverflow)
    #expect(d.typedLocation == nil)
}

@Test func dxcDiagnosticCombinedMetadataAndPathBoundary() throws {
    let root = try JSON.parse("{}")
    do {
        _ = try root.read { try $0["/~"] }
        Issue.record("Expected missing member")
    } catch let error as JSONAccessFailure {
        let d = try error.structuredDiagnostic(includeLocation: true)
        let metadata = UInt64(d.family.utf8.count + d.category.utf8.count + d.code.utf8.count)
        var limits = JSONLimits.balanced; limits[.diagnosticBytes] = metadata + 5
        #expect(try error.structuredDiagnostic(includeLocation: true, limits: limits).typedLocation == [.key("/~")])
        limits[.diagnosticBytes] -= 1
        #expect(try dxcCoreFailure { try error.structuredDiagnostic(includeLocation: true, limits: limits) }?.resource?.metric == .diagnosticBytes)
        #expect(try error.structuredDiagnostic(limits: limits).typedLocation == nil)
    }
}

@Test func dxcSharedLocationsAndDiagnosticsCancelAndReuse() async throws {
    let root = try JSON.parse(#"{"a":[null]}"#), path: [JSONLocationComponent] = [.key("a"), .index(0)]
    let pointer = try JSONPointer.fromLocation(path)
    let cancelled = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        #expect(throws: CancellationError.self) { try JSONPointer.fromLocation(path) }
        #expect(throws: CancellationError.self) { try pointer.typedLocation(in: root) }
        #expect(throws: CancellationError.self) { try root.read { try $0.selecting(location: path) } }
        #expect(throws: CancellationError.self) { try JSONStructuredDiagnostic.classify(CancellationError()) }
    }
    await cancelled.value
    try await withThrowingTaskGroup(of: Bool.self) { group in
        for _ in 0..<4 { group.addTask { try pointer.typedLocation(in: root) == path && root.read { try $0.selecting(location: path).requiredValue() } == .null } }
        for try await result in group { #expect(result) }
    }
}
