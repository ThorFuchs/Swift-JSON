// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSON
import JSONFoundationModels
import Testing

/// Stands in for `GeneratedContent`: the framework keeps numbers as binary64.
private struct Binary64Content { let text: String }

private func binary64Roundtrip(_ text: String) throws -> Binary64Content {
    // Rewrites every number token through Double, like a binary64 representation.
    let pattern = try NSRegularExpression(pattern: #"-?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?"#)
    var result = text
    for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
        let range = Range(match.range, in: text)!
        result.replaceSubrange(range, with: "\(Double(text[range])!)")
    }
    return Binary64Content(text: result)
}

private struct Rejected: Error {}

@Test func exportReturnsContentOnlyWhenTheFrameworkKeepsTheExactValue() throws {
    let value = try JSONParser().parse(#"{"name": "Pasta", "minutes": 12, "steps": ["boil", "eat"], "vegan": true}"#)
    let content = try JSONGenerationBoundary.export(value, limits: .balanced,
                                                    make: { Binary64Content(text: $0) }, read: { $0.text })
    #expect(try JSONParser().parse(content.text) == value)
    // Reordered keys and a different number spelling are still the same value.
    let reordered = try JSONGenerationBoundary.export(value, limits: .balanced, make: { _ in "" },
        read: { _ in #"{"vegan": true, "steps": ["boil", "eat"], "minutes": 1.2e1, "name": "Pasta"}"# })
    #expect(reordered == "")
}

@Test func exportRejectsValuesTheFrameworkWouldRound() throws {
    for text in ["9007199254740993", #"{"price": 0.1000000000000000000000000001}"#, "[9223372036854775807]"] {
        let value = try JSONParser().parse(text)
        #expect(throws: JSONGenerationFailure(.changedValue)) {
            _ = try JSONGenerationBoundary.export(value, limits: .balanced, make: binary64Roundtrip, read: { $0.text })
        }
    }
    let safe = try JSONParser().parse("[9007199254740992, 0.5, -3]")
    _ = try JSONGenerationBoundary.export(safe, limits: .balanced, make: binary64Roundtrip, read: { $0.text })
}

@Test func frameworkErrorsBecomeFixedReasonsWithoutForeignText() throws {
    #expect(throws: JSONGenerationFailure(.frameworkRejected)) {
        _ = try JSONGenerationBoundary.export(.null, limits: .balanced,
                                              make: { _ -> String in throw Rejected() }, read: { $0 })
    }
    // A malformed representation is a strict parse failure, never repaired.
    #expect(throws: JSONFailure.self) {
        _ = try JSONGenerationBoundary.importJSON(limits: .balanced) { "{'a': 1}" }
    }
    // Library failures and cancellation keep their identity.
    #expect(throws: JSONGenerationFailure(.incompleteContent)) {
        _ = try JSONGenerationBoundary.foreign { () -> Int in throw JSONGenerationFailure(.incompleteContent) }
    }
    // A framework's CancellationError becomes the library's cancellation failure.
    #expect(throws: JSONFailure.cancelled) {
        _ = try JSONGenerationBoundary.foreign { () -> Int in throw CancellationError() }
    }
}

@Test func importParsesStrictlyUnderTheCallersLimits() throws {
    let value = try JSONGenerationBoundary.importJSON(limits: .balanced) { #"{"a": [1, 2.50, "x"]}"# }
    #expect(value["a"]?.arrayValue?.count == 3)
    #expect(value["a"]?.arrayValue?[1].numberValue?.originalLexeme == "2.50")
    var limits = JSONLimits.balanced
    limits[.inputBytes] = 4
    #expect(throws: JSONFailure.self) {
        _ = try JSONGenerationBoundary.importJSON(limits: limits) { #"{"a": 1}"# }
    }
}
