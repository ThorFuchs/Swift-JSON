// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONSchemaExamples
import Testing

@Test func dxcCertifiedExampleFailureRetainsFamilyWithoutAssociatedProofPayload() throws {
    let d = try JSONSchemaExampleFailure.searchExhausted(attempts: 8).structuredDiagnostic()
    #expect(d.family == "JSONSchemaExampleFailure" && d.code == "searchExhausted" && d.typedLocation == nil)
}
