// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONSchema
import Testing

@Test func dxcSchemaDiagnosticDistinguishesDeclarationPointerAndInstance() throws {
    let pointer = try JSONPointer(parsing: "/properties/0")
    let error = JSONSchemaCompilationFailure(.reference, location: pointer)
    let shown = try error.structuredDiagnostic(includeLocation: true)
    #expect(shown.family == "JSONSchemaCompilationFailure" && shown.code == "reference")
    #expect(shown.declarationPointer == pointer && shown.typedLocation == nil && shown.sourceLocation == nil)
    #expect(try error.structuredDiagnostic().declarationPointer == nil)
    var limits = JSONLimits.balanced; limits[.pointerTokens] = 1
    #expect(throws: JSONFailure.self) { try error.structuredDiagnostic(includeLocation: true, limits: limits) }
    #expect(try error.structuredDiagnostic(limits: limits).declarationPointer == nil)
}

@Test func dxcSchemaVerdictAndOperationalFailuresStayDistinct() throws {
    let schema = try JSONSchemaCompiler().compileRaw(JSON.parse(#"{"type":"integer"}"#))
    let verdict = try schema.validateDetailed("not an integer")
    #expect(!verdict.isValid)
    let d = try JSONSchemaEvaluationFailure(.nonproductiveReference).structuredDiagnostic()
    #expect(d.family == "JSONSchemaEvaluationFailure" && d.code == "nonproductiveReference")
    #expect(d.typedLocation == nil)
    let p = try JSONSchemaProviderFailure.limitExceeded(metric: .metadataBytes, limit: 3, attempted: 4).structuredDiagnostic()
    #expect(p.family == "JSONSchemaProviderFailure" && p.resourceMetric == "metadataBytes" && p.resourceLimit == 3 && p.resourceAttemptedUsage == 4)
}
