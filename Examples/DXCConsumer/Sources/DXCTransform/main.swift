// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONTransform

do {
    _ = try JSONTransformProgram.compile("(")
    fatalError("Expected compilation refusal")
} catch let error as JSONTransformFailure {
    let d = try error.structuredDiagnostic(includeLocation: true)
    precondition(d.family == "JSONTransformFailure" && d.code == error.code && d.byteOffset == error.byteOffset)
}
let definition = try JSONTransformDefinitionFailure.limitExceeded(metric: "unrecognized caller data", limit: 2, attempted: 3).structuredDiagnostic()
precondition(definition.resourceMetric == nil && definition.resourceLimit == 2)
let selection = try JSONTransformSelectionFailure.foreignPosition.structuredDiagnostic()
precondition(selection.code == "foreignPosition")
print("DXC Transform PASS")
