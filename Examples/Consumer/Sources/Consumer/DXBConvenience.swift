// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSON
import JSONSchema
import JSONPath
import JSONPatch

func runDXBConvenience() throws {
    let parser = JSONParser()
    let legacyParse = parser.parseWithReport
    let text = #"{"n":9007199254740993,"ok":true}"#
    let data = Data(text.utf8)
    let original = try legacyParse(Array(data))
    let a = try parser.parseTextWithReport(text)
    let b = try parser.parseDataWithReport(data)
    let document = try parser.parseDocumentWithReport(data)
    precondition(a.result == original.result && b.result == a.result && document.result.root == a.result)
    let compiler = JSONSchemaCompiler()
    let legacyCompile = compiler.compile
    let raw = try JSON.parse(#"{"type":"object","required":["n"]}"#)
    let prior = try legacyCompile(JSONSchemaDocument(raw), .empty)
    let schema = try compiler.compileRaw(raw)
    let verdict = try schema.validateWithReport(a.result)
    let priorVerdict = try prior.validate(a.result)
    let detail = try schema.validateDetailed(a.result)
    let detailReport = try schema.validateDetailedWithReport(a.result)
    precondition(verdict.result.isValid && priorVerdict.isValid && detail.isValid && detailReport.result.isValid)
    let query = try JSONPathCompiler().compile("$['n','n']")
    let matches = try query.evaluate(a.result)
    let report = try query.evaluateWithReport(a.result)
    precondition(matches.count == 2 && matches.map(\.value) == report.result.map(\.value))
    let patch = try JSONPatch(operations: [.remove(path: JSONPointer(parsing: ""))])
    let legacyPatch = patch.applyingWithReport
    let initial = try legacyPatch(.document(matches[0].value), .init())
    let removed = try patch.applyingDocumentWithReport(to: matches[0].value)
    precondition(removed.result == .removed && removed.statistics == initial.statistics)
    let written = try JSONWriter(options: .init(numberStyle: .preserved)).writeStringWithReport(matches[0].value)
    precondition(written.result == "9007199254740993")
    print("DXB_PUBLIC_CONSUMER passed additions=11 legacy_references=3")
}
