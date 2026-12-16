// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONRendering

let html = try JSONHTMLFailure.limitExceeded(.domNodes, limit: 3, attempted: 4).structuredDiagnostic()
let export = try JSONExportFailure.counterOverflow(.preparedBytes).structuredDiagnostic()
let pdf = try JSONPDFFailure.timedOut.structuredDiagnostic()
precondition(html.resourceMetric == "domNodes" && html.resourceLimit == 3 && html.resourceAttemptedUsage == 4)
precondition(export.resourceOverflow && pdf.family == "JSONPDFFailure" && pdf.code == "timedOut")
print("DXC HTML PASS")
