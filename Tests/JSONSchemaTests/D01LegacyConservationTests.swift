// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSON
import JSONSchema
import Testing

// These witnesses record the exact Q03.3 verdict, ordered issues/annotations,
// default writer output and all 49 validation counters plus peak retention.
private func legacySnapshot() throws -> [String] {
    let cases: [(String, String, String, Bool)] = [
        ("false", "false", "null", false),
        ("reference", ##"{"$id":"https://e.test/root","$defs":{"x":{"type":"number","minimum":5}},"properties":{"a":{"$ref":"#/$defs/x"},"b":{"$ref":"#/$defs/x"}}}"##, #"{"a":"bad","b":2}"#, false),
        ("any-success", #"{"anyOf":[{"type":"number","title":"number"},{"properties":{"a":true},"title":"object"}],"unevaluatedProperties":false,"default":7}"#, #"{"a":1}"#, true),
        ("any-failure", #"{"anyOf":[{"type":"number"},{"type":"string"}],"not":{"type":"boolean"}}"#, "false", true),
        ("contains", #"{"contains":{"type":"number"},"minContains":2,"unevaluatedItems":false}"#, #"[1,"bad"]"#, true),
        ("condition", #"{"if":{"required":["a"]},"then":{"properties":{"a":{"type":"number"}}},"else":{"properties":{"b":true}},"unevaluatedProperties":false}"#, #"{"b":2}"#, true),
        ("best-effort", #"{"allOf":[false,false]}"#, "null", false)
    ]
    var rows: [String] = []
    for (id, schemaText, instanceText, annotations) in cases {
        let plan = try JSONSchemaCompiler().compileWithReport(JSONParser().parse(schemaText)).result
        let instance = try JSONParser().parse(instanceText)
        for (style, name) in [(JSONValidationOutput.flag, "flag"), (.basic, "basic")] {
            var limits = JSONLimits.balanced
            if id == "best-effort" { limits[.issues] = 1 }
            let report = try JSONSchemaValidator(options: .init(limits: limits, output: style,
                diagnosticPolicy: id == "best-effort" ? .bestEffort : .complete,
                collectAnnotations: annotations)).validateWithReport(instance, against: plan)
            let result = report.result
            let flat = try JSONWriter().writeString(result.output())
            // Legacy flag can retain annotations internally even though its
            // projection hides them. Compare those records explicitly as well.
            let issues = result.issues.map { [$0.instanceLocation.string, $0.keywordLocation.string, $0.absoluteKeywordLocation?.string ?? "", $0.keyword.string].joined(separator: "|") }.joined(separator: ";")
            let annotations = try result.annotations.map { [$0.instanceLocation.string, $0.keywordLocation.string, $0.absoluteKeywordLocation?.string ?? "", $0.keyword.string, try JSONWriter().writeString($0.value)].joined(separator: "|") }.joined(separator: ";")
            let stats = report.statistics
            let counts = JSONResourceMetric.allCases.map { String(stats[$0]) }.joined(separator: ",")
            rows.append([id, name, String(result.isValid), String(result.diagnosticsComplete), flat, issues, annotations, String(stats.accountingVersion), stats.domain.rawValue, String(stats.peakLogicalRetainedBytes), counts].joined(separator: "\t"))
        }
    }
    return rows
}

@Test func d01LegacyVerdictsCoordinatesAndAllCountersAreConserved() throws {
    let rows = try legacySnapshot()
    #expect(rows.count == 14)
    let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures/Schema/D01LegacyValidationSnapshot.tsv")
    let actual = Data((rows.joined(separator: "\n") + "\n").utf8)
    #expect(actual == (try Data(contentsOf: fixture)))
}
