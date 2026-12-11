// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSON
import Testing

@Test func patch121NumberFailureLocations() throws {
    // Preserve all six donor vectors and extend EOF and exponent cases.
    let cases: [(String, UInt64)] = [
        ("01", 0), (#"{"a": 01}"#, 6), ("[1, -]", 4), ("[1.]", 1),
        (#"{"a": 1e}"#, 6), ("{\"\u{1F600}\": -01}", 9), (" \r\n-", 3), ("1e+", 0),
    ]
    let parser = JSONParser()
    for (text, offset) in cases {
        let bytes = Array(text.utf8), data = Data(bytes)
        let operations: [() throws -> JSON] = [
            { try JSON.parse(text) }, { try parser.parse(bytes) }, { try parser.parse(data) },
            { try parser.parseWithReport(bytes).result }, { try parser.parseTextWithReport(text).result },
            { try parser.parseDataWithReport(data).result }, { try parser.parseDocument(data).root },
            { try parser.parseDocumentWithReport(data).result.root }, { try parser.decode(JSON.self, from: data) },
        ]
        for parse in operations {
            do { _ = try parse(); Issue.record("Accepted malformed number: \(text)") }
            catch let failure as JSONFailure {
                #expect(failure.category == .syntax && failure.code == .invalidNumber && failure.resource == nil)
                #expect(failure.location == JSONSourceLocation(byteOffset: offset))
                #expect(JSONDiagnostic(failure).failure == failure)
                #expect(try failure.structuredDiagnostic().sourceLocation == nil)
                #expect(try failure.structuredDiagnostic(includeLocation: true).sourceLocation == failure.location)
            }
        }
    }
}

@Test func patch121StandaloneAndResourceFailureIdentity() throws {
    do { _ = try JSONNumber(parsing: "01"); Issue.record("Accepted malformed standalone number") }
    catch let failure as JSONFailure {
        #expect(failure.category == .syntax && failure.code == .invalidNumber && failure.location == nil && failure.resource == nil)
    }
    for metric in [JSONResourceMetric.numberTokenBytes, .numericWorkUnits] {
        var limits = JSONLimits.balanced; limits[metric] = 1
        let parser = JSONParser(options: .init(limits: limits))
        do { _ = try parser.parse("01"); Issue.record("Resource exhaustion lost") }
        catch let failure as JSONFailure {
            #expect(failure.category == .resource && failure.code == .limitExceeded && failure.location == nil)
            #expect(failure.resource?.metric == metric && failure.resource?.limit == 1 && failure.resource?.attemptedUsage == 2)
        }
    }
}

@Test func patch121NumericBudgetBoundaries() throws {
    let samples = ["[0,1,10000,9007199254740993]", "[0.25,1.25,-2.5e3]",
                   "[[0,0.123456],[1,1.623456]]", "[[1700000000,0.001],[1700000001,-0.002]]"]
    var tuned = JSONLimits.balanced
    for metric in [JSONResourceMetric.workUnits, .numericWorkUnits] { tuned[metric] = JSONLimits.offline[metric] }
    for metric in JSONResourceMetric.allCases where metric != .workUnits && metric != .numericWorkUnits {
        #expect(tuned[metric] == JSONLimits.balanced[metric])
    }
    for sample in samples {
        let original = try JSONParser().parseTextWithReport(sample)
        #expect(try JSONParser(options: .init(limits: tuned)).parseTextWithReport(sample).statistics == original.statistics)
        let numeric = original.statistics[.numericWorkUnits]
        #expect(numeric > 0 && original.statistics[.workUnits] >= numeric)
        var exact = JSONLimits.balanced; exact[.numericWorkUnits] = numeric
        #expect(try JSONParser(options: .init(limits: exact)).parseTextWithReport(sample).statistics == original.statistics)
        exact[.numericWorkUnits] -= 1
        do { _ = try JSONParser(options: .init(limits: exact)).parseTextWithReport(sample); Issue.record("Accepted N-1 numeric budget") }
        catch let failure as JSONFailure {
            #expect(failure.category == .resource && failure.resource?.metric == .numericWorkUnits)
            #expect(failure.resource?.limit == numeric - 1 && failure.resource?.attemptedUsage == numeric)
        }
    }
}
