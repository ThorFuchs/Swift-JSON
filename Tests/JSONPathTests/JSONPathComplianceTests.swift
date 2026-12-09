// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSON
@testable import JSONPath
import Testing

// A nodelist is ordered and preserves occurrences. For non-deterministic
// upstream cases, the values and normalized paths must match one paired variant.
private func matchesCTS(_ actual: [JSONPathMatch], values: [JSON], paths: [JSON]) -> Bool {
    guard actual.count == values.count, actual.count == paths.count else { return false }
    for i in actual.indices {
        guard actual[i].value == values[i], let path = paths[i].stringValue,
              actual[i].normalizedPath.utf8.elementsEqual(path.utf8) else { return false }
    }
    return true
}

@Test func independentJSONPathComplianceCTS() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let bytes = try Data(contentsOf: root.appendingPathComponent("Fixtures/External/jsonpath/cts.json"))
    let cases = try #require(JSONParser(options: .init(limits: .offline)).parse(bytes).objectValue?["tests"]?.arrayValue)
    try #require(cases.count == 753)
    var invalid = 0, evaluated = 0, alternatives = 0, passed = 0
    var syntaxAccepted = 0, validRejected = 0, mismatch = 0, operational = 0, policy = 0
    for (index, record) in cases.enumerated() {
        let fields = try #require(record.objectValue)
        let query = try #require(fields["selector"]?.stringValue)
        let name = try #require(fields["name"]?.stringValue)
        let label = "CTS[\(index)] \(name)"
        let expectsInvalid = fields["invalid_selector"] == .boolean(true)
        if expectsInvalid { invalid += 1 } else { evaluated += 1 }
        if fields["results"] != nil { alternatives += 1 }
        let plan: JSONPathPlan
        do { plan = try JSONPathCompiler.compile(query, limits: .offline).result }
        catch let failure as JSONPathSyntaxFailure {
            if failure.reason == .nestingLimit {
                policy += 1; Issue.record("\(label): policy refusal \(failure) query=\(query.debugDescription)")
            } else if expectsInvalid { passed += 1 }
            else { validRejected += 1; Issue.record("\(label): valid query rejected \(failure) query=\(query.debugDescription)") }
            continue
        } catch let failure as JSONFailure where failure.category == .syntax {
            if expectsInvalid { passed += 1 }
            else { validRejected += 1; Issue.record("\(label): valid query rejected \(failure) query=\(query.debugDescription)") }
            continue
        } catch {
            operational += 1; Issue.record("\(label): compilation operational failure \(error) query=\(query.debugDescription)"); continue
        }
        if expectsInvalid {
            syntaxAccepted += 1; Issue.record("\(label): invalid query accepted query=\(query.debugDescription)"); continue
        }
        let document = try #require(fields["document"])
        let variants: [[JSON]], pathVariants: [[JSON]]
        if let options = fields["results"]?.arrayValue {
            let pathOptions = try #require(fields["results_paths"]?.arrayValue)
            try #require(options.count >= 2 && options.count == pathOptions.count)
            variants = try options.map { try #require($0.arrayValue) }
            pathVariants = try pathOptions.map { try #require($0.arrayValue) }
        } else {
            variants = [try #require(fields["result"]?.arrayValue)]
            pathVariants = [try #require(fields["result_paths"]?.arrayValue)]
        }
        for (values, paths) in zip(variants, pathVariants) {
            try #require(values.count == paths.count && paths.allSatisfy { $0.stringValue != nil })
        }
        do {
            let actual = try JSONPathEvaluator.evaluate(document, using: plan, limits: .offline).result
            if zip(variants, pathVariants).contains(where: { matchesCTS(actual, values: $0.0, paths: $0.1) }) { passed += 1 }
            else {
                mismatch += 1
                Issue.record("\(label): nodelist mismatch query=\(query.debugDescription) actualPaths=\(actual.map(\.normalizedPath)) expectedPaths=\(pathVariants)")
            }
        } catch {
            operational += 1; Issue.record("\(label): evaluation operational failure \(error) query=\(query.debugDescription)")
        }
    }
    #expect(invalid == 270 && evaluated == 483 && alternatives == 9)
    #expect(passed + syntaxAccepted + validRejected + mismatch + operational + policy == cases.count)
    print("JSONPATH_CTS total=\(cases.count) pass=\(passed) invalidAccepted=\(syntaxAccepted) validRejected=\(validRejected) mismatch=\(mismatch) operational=\(operational) policy=\(policy) invalid=\(invalid) evaluated=\(evaluated) alternatives=\(alternatives)")
    #expect(passed == cases.count)
}
