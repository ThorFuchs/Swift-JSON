// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONSchemaExamples

let d = try JSONSchemaExampleFailure.searchExhausted(attempts: 8).structuredDiagnostic()
precondition(d.family == "JSONSchemaExampleFailure" && d.code == "searchExhausted" && d.typedLocation == nil)
print("DXC Examples PASS")
