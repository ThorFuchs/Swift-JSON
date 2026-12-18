// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSON
import JSONSchema
import JSONPath
import JSONPatch

func runDXBConvenience() throws {
    let parser = JSONParser()
    let text = #"{"n":9007199254740993,"ok":true}"#
    let data = Data(text.utf8)
    let original = try JSONOperationReport.collecting { statistics in try parser.parse(Array(data), statistics: &statistics) }
    let a = try JSONOperationReport.collecting { statistics in try parser.parseText(text, statistics: &statistics) }
    let b = try JSONOperationReport.collecting { statistics in try parser.parseData(data, statistics: &statistics) }
    let document = try JSONOperationReport.collecting { statistics in try parser.parseDocument(data, statistics: &statistics) }
    precondition(a.result == original.result && b.result == a.result && document.result.root == a.result)
    let compiler = JSONSchemaCompiler()
    let legacyCompile = compiler.compile
    let raw = try JSON.parse(#"{"type":"object","required":["n"]}"#)
    let prior = try legacyCompile(JSONSchemaDocument(raw), .empty)
    let schema = try compiler.compileRaw(raw)
    let verdict = try JSONOperationReport.collecting { statistics in try schema.validate(a.result, statistics: &statistics) }
    let priorVerdict = try prior.validate(a.result)
    let detail = try schema.validateDetailed(a.result)
    let detailReport = try JSONOperationReport.collecting { statistics in try schema.validateDetailed(a.result, statistics: &statistics) }
    precondition(verdict.result.isValid && priorVerdict.isValid && detail.isValid && detailReport.result.isValid)
    let query = try JSONPathCompiler().compile("$['n','n']")
    let matches = try query.evaluate(a.result)
    let report = try JSONOperationReport.collecting { statistics in try query.evaluate(a.result, statistics: &statistics) }
    precondition(matches.count == 2 && matches.map(\.value) == report.result.map(\.value))
    let patch = try JSONPatch(operations: [.remove(path: JSONPointer(parsing: ""))])
    let initial = try JSONOperationReport.collecting { statistics in
        try patch.applying(to: JSONPatchResult.document(matches[0].value), options: .init(), statistics: &statistics)
    }
    let removed = try JSONOperationReport.collecting { statistics in try patch.applying(to: matches[0].value, statistics: &statistics) }
    precondition(removed.result == .removed && removed.statistics == initial.statistics)
    let written = try JSONOperationReport.collecting { statistics in try JSONWriter(options: .init(numberStyle: .preserved)).writeString(matches[0].value, statistics: &statistics) }
    precondition(written.result == "9007199254740993")
    print("DXB_PUBLIC_CONSUMER passed additions=11 legacy_references=3")
}
