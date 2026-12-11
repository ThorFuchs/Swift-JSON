// SPDX-License-Identifier: Apache-2.0
import JSON
@testable import JSONInspection
import Testing

@Test func dxcInspectionDiagnosticsPreserveTypedLocationsAndRefuseUnboundedProjection() throws {
    let first: [JSONLocationComponent] = [.key("0")], second: [JSONLocationComponent] = [.index(0)]
    let failure = JSONGraphFailure.duplicateNodeID(first: first, second: second)
    let d = try failure.structuredDiagnostic(includeLocation: true)
    #expect(d.family == "JSONGraphFailure" && d.code == "duplicateNodeID" && d.typedLocation == second)
    #expect(try failure.structuredDiagnostic().typedLocation == nil)
    let projection = try JSONP2ProjectionFailure.nonNumericCell(at: second, kind: .string).structuredDiagnostic(includeLocation: true)
    #expect(projection.family == "JSONP2ProjectionFailure" && projection.typedLocation == second)
    let tree = try JSONProjectionFailure.nonObjectRow(at: first, kind: .array).structuredDiagnostic(includeLocation: true)
    #expect(tree.family == "JSONProjectionFailure" && tree.typedLocation == first)
    var limits = JSONLimits.balanced; limits[.pointerTokens] = 0
    #expect(throws: JSONFailure.self) { try failure.structuredDiagnostic(includeLocation: true, limits: limits) }
}

@Test func dxcInspectionCapacityProjectionNeverTrapsOnCallerConstructedNegative() throws {
    let batch = try JSONInspectionBatchFailure.requestLimitExceeded(limit: -1, actual: 2).structuredDiagnostic()
    #expect(batch.family == "JSONInspectionBatchFailure" && batch.resourceLimit == nil && batch.resourceAttemptedUsage == 2)
    let shape = try JSONShapeInspectionFailure.columnLimitExceeded(limit: 3).structuredDiagnostic()
    #expect(shape.family == "JSONShapeInspectionFailure" && shape.resourceMetric == "columns" && shape.resourceLimit == 3)
    let snapshot = try JSONStructuralSnapshotFailure.ordinalOutOfBounds(10).structuredDiagnostic()
    #expect(snapshot.family == "JSONStructuralSnapshotFailure" && snapshot.code == "ordinalOutOfBounds")
    let store = JSONStoreFailure(.capacityExceeded, phase: .metadata, domain: .operation, capacity: .records, limit: 4)
    let d = try store.structuredDiagnostic(includeLocation: true)
    #expect(d.family == "JSONStoreFailure" && d.code == "capacityExceeded" && d.resourceMetric == "records" && d.resourceLimit == 4 && d.typedLocation == nil)
}
