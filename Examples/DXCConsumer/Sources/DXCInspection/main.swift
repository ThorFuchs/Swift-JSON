// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONInspection

let first: [JSONLocationComponent] = [.key("0")], second: [JSONLocationComponent] = [.index(0)]
let failure = JSONGraphFailure.duplicateNodeID(first: first, second: second)
let located = try failure.structuredDiagnostic(includeLocation: true)
let hidden = try failure.structuredDiagnostic()
precondition(located.code == "duplicateNodeID" && located.typedLocation == second && hidden.typedLocation == nil)
let batch = try JSONInspectionBatchFailure.requestLimitExceeded(limit: 4, actual: 5).structuredDiagnostic()
precondition(batch.resourceLimit == 4 && batch.resourceAttemptedUsage == 5)
print("DXC Inspection PASS")
