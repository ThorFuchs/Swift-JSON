// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONRendering
import Testing

@Test func dxcRenderingDiagnosticFamiliesAndResourceMetrics() throws {
    let html = try JSONHTMLFailure.limitExceeded(.domNodes, limit: 2, attempted: 3).structuredDiagnostic()
    #expect(html.family == "JSONHTMLFailure" && html.resourceMetric == "domNodes" && html.resourceLimit == 2 && html.resourceAttemptedUsage == 3)
    let export = try JSONExportFailure.counterOverflow(.preparedBytes).structuredDiagnostic()
    #expect(export.family == "JSONExportFailure" && export.resourceOverflow && export.resourceAttemptedUsage == nil)
    let pdf = try JSONPDFFailure.timedOut.structuredDiagnostic()
    #expect(pdf.family == "JSONPDFFailure" && pdf.code == "timedOut" && pdf.resourceMetric == nil)
}
