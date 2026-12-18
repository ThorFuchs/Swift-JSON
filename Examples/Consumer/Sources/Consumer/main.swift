// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSON
import JSONSchema
import JSONStreaming
import JSONPatch
import JSONRendering
import JSONPath

func requireSendable<T: Sendable>(_ value: T) {}
let exact = try JSONNumber(parsing: "9007199254740993")
let object = try JSONObject.build {
    try $0.append("count", value: .number(exact))
    try $0.append("note", value: .null)
}
let value: JSON = .object(object)
requireSendable(value)
requireSendable(JSONLimits.balanced)
requireSendable(JSONFailure(.syntax, code: .invalidSyntax))
let count = try exact.integer(as: Int64.self)
precondition(count == 9_007_199_254_740_993)
precondition(object.presence(of: "note") == .null)
let pathPlan = try JSONPathCompiler().compile("$['count','count','note']")
let pathReport = try JSONOperationReport.collecting { statistics in try JSONPathEvaluator().evaluate(value, using: pathPlan, statistics: &statistics) }
precondition(pathReport.result.map(\.value) == [.number(exact), .number(exact), .null])
precondition(pathReport.result.map(\.normalizedPath) == ["$['count']", "$['count']", "$['note']"])
requireSendable(pathPlan); requireSendable(pathReport)
print("JSONPATH_ARCHIVE_CONSUMER passed occurrences=3 exact_number=1 null=1")
var schemaLimits = JSONLimits.balanced
schemaLimits[.workUnits] = 150
var builderFailure: JSONFailure?
do {
    _ = try JSONSchemaBuilder.object(limits: schemaLimits) { builder in
        try builder.append("description", value: .string(String(repeating: "x", count: 100)))
    }
} catch let error as JSONFailure { builderFailure = error }
precondition(builderFailure?.resource?.metric == .workUnits)
precondition(builderFailure?.resource?.domain == .schemaCompilation)
print("SCHEMA_BUILDER_CUMULATIVE_BUDGET passed limit=150 minimum_payload_scans=200")
let originalWriterOptions: (JSONLimits, Int?, JSONWritingOptions.KeyOrder, JSONNumberTextStyle) -> JSONWritingOptions = JSONWritingOptions.init
precondition(originalWriterOptions(.balanced, nil, .insertion, .normalized).indentationUnit == .spaces)
let htmlRenderer = JSONHTMLRenderer(options: .init(title: "Public exact values", indentation: 1, indentationUnit: .tabs))
requireSendable(htmlRenderer)
let htmlReport = try JSONHTMLRenderReport.collecting { statistics in try htmlRenderer.render(value, statistics: &statistics) }
requireSendable(htmlReport)
precondition(htmlReport.statistics.renderedJSONNodes == 3)
precondition(htmlReport.statistics.operation[.nodes] == 3)
precondition(htmlReport.statistics.documentBytes == UInt64(htmlReport.result.count))
precondition(String(decoding: htmlReport.result, as: UTF8.self).contains("9007199254740993"))
var htmlLimits = JSONHTMLLimits()
htmlLimits.core[.workUnits] = htmlReport.statistics.operation[.workUnits] - 1
do {
    _ = try JSONHTMLRenderer(options: .init(title: "Public exact values", indentation: 1, indentationUnit: .tabs, limits: htmlLimits)).render(value)
    fatalError("HTML cumulative budget reset")
} catch let error as JSONFailure { precondition(error.resource?.metric == .workUnits) }
print("JSONHTML_PUBLIC_CONSUMER passed roots=1 exact_number=1 cumulative_refusal=1")
runD01LegacyAPICheck()
try runD01DetailedAPICheck()
try runDXBConvenience()
try runREADMEExamples()
try await runProductExamples()
print("Consumer passed: exact values/Codable/Pointer, Patch/Merge Patch, schema documents/registry, streams/sink, reports and Sendable; immutable schema compilation/evaluation/output/inspection")

let interactiveReport = try JSONHTMLRenderReport.collecting { statistics in try JSONHTMLRenderer(options: .init(presentation: .interactive)).render(value, statistics: &statistics) }
requireSendable(interactiveReport)
precondition(interactiveReport.statistics.operation[.nodes] == htmlReport.statistics.operation[.nodes])
precondition(interactiveReport.statistics.copyJSONBytes > 0 && interactiveReport.statistics.metadataBytes > 0)
var interactiveLimits = JSONHTMLLimits()
interactiveLimits.core[.workUnits] = interactiveReport.statistics.operation[.workUnits] - 1
var refusedInteractive = false
do { _ = try JSONHTMLRenderer(options: .init(limits: interactiveLimits, presentation: .interactive)).render(value) }
catch let failure as JSONFailure { precondition(failure.category == .resource); refusedInteractive = true }
precondition(refusedInteractive)
print("JSONHTML_INTERACTIVE_PUBLIC_CONSUMER passed exact_metadata=1 cumulative_refusal=1")

var diagnosticOptions = JSONHTMLRenderingOptions(presentation: .interactive)
diagnosticOptions.annotations = [
    .init(path: [.key("count")], severity: .information, message: "Caller selected the exact value"),
    .init(path: [.key("missing"), .index(0)], severity: .error, message: "Missing instance value")]
requireSendable(diagnosticOptions.annotations)
let mappedDocument = try JSONParser().parseDocument(JSONWriter(options: .init(numberStyle: .preserved)).write(value))
let diagnosticRenderer = JSONHTMLRenderer(options: diagnosticOptions)
let diagnosticReport = try JSONHTMLRenderReport.collecting { statistics in try diagnosticRenderer.renderString(mappedDocument, statistics: &statistics) }
requireSendable(diagnosticReport)
precondition(diagnosticReport.statistics.annotations == 2)
precondition(diagnosticReport.statistics.operation[.nodes] == 3)
precondition(diagnosticReport.result.contains("Value source span:") && diagnosticReport.result.contains("Parent source span:"))
precondition(diagnosticReport.result.contains("Missing target; nearest existing parent"))
let unmappedDiagnosticHTML = try diagnosticRenderer.renderString(mappedDocument.replacingRoot(value))
precondition(!unmappedDiagnosticHTML.contains("source span:"))
print("JSONHTML_ANNOTATION_PUBLIC_CONSUMER passed typed_targets=2 coherent_spans=2 replaced_spans=0")

try runE2CoreExamples()
try runE2BridgeExamples()
try runE2SchemaExamples()
print("ERGONOMICS_PUBLIC_CONSUMER passed guides=3")
