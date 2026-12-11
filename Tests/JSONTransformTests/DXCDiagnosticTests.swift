// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONTransform
import Testing

@Test func dxcTransformDefinitionDiagnosticOnlyAdmitsKnownMetricNames() throws {
    let known = try JSONTransformDefinitionFailure.limitExceeded(metric: "sourceBytes", limit: 2, attempted: 3).structuredDiagnostic()
    #expect(known.family == "JSONTransformDefinitionFailure" && known.resourceMetric == "sourceBytes" && known.resourceLimit == 2)
    let hostile = try JSONTransformDefinitionFailure.limitExceeded(metric: String(repeating: "private", count: 10000), limit: 2, attempted: 3).structuredDiagnostic()
    #expect(hostile.resourceMetric == nil && hostile.resourceAttemptedUsage == 3)
    let selection = try JSONTransformSelectionFailure.foreignPosition.structuredDiagnostic()
    #expect(selection.family == "JSONTransformSelectionFailure" && selection.code == "foreignPosition")
}

@Test func dxcTransformDiagnosticRetainsProductFailureIdentity() throws {
    do {
        _ = try JSONTransformProgram.compile("(")
        Issue.record("Expected compile failure")
    } catch let error as JSONTransformFailure {
        let d = try error.structuredDiagnostic(includeLocation: true)
        #expect(d.family == "JSONTransformFailure" && d.code == error.code && d.category == error.category.rawValue)
        #expect(d.byteOffset == error.byteOffset && d.typedLocation == nil)
    }
}
