// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONSchema

let pointer = try JSONPointer(parsing: "/properties/0")
let failure = JSONSchemaCompilationFailure(.reference, location: pointer)
let d = try failure.structuredDiagnostic(includeLocation: true)
precondition(d.declarationPointer == pointer && d.typedLocation == nil && d.code == "reference")
let compiled = try JSONSchemaCompiler().compileRaw(JSON.parse(#"{"type":"integer"}"#))
let verdict = try compiled.validateDetailed("wrong kind")
precondition(!verdict.isValid) // a completed invalidity is not a thrown error
let op = try JSONSchemaEvaluationFailure(.nonproductiveReference).structuredDiagnostic()
precondition(op.family == "JSONSchemaEvaluationFailure" && op.code == "nonproductiveReference")
let provider = try JSONSchemaProviderFailure.limitExceeded(metric: .metadataBytes, limit: 3, attempted: 4).structuredDiagnostic()
precondition(provider.resourceMetric == "metadataBytes" && provider.resourceAttemptedUsage == 4)
print("DXC Schema PASS")
