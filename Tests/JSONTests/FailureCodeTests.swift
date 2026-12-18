// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSON
import Testing

@Test func failureCodesStayStringsAndAcceptUnknownSpellings() throws {
    let failure = JSONFailure(.syntax, code: .invalidSyntax)
    #expect(failure.code == .invalidSyntax)
    #expect(failure.code.rawValue == "invalidSyntax")
    #expect("\(failure.code)/\(failure.category)" == "invalidSyntax/syntax")
    let encoded = try JSONEncoder().encode([failure.code])
    #expect(String(decoding: encoded, as: UTF8.self) == #"["invalidSyntax"]"#)
    let future = try JSONDecoder().decode([JSONFailure.Code].self, from: Data(#"["addedInTwoPointOne"]"#.utf8))
    #expect(future == [JSONFailure.Code(rawValue: "addedInTwoPointOne")])
    let domain = try JSONDecoder().decode(JSONOperationDomain.self, from: Data(#""parsing""#.utf8))
    #expect(domain == .parsing)
    switch failure.code {
    case .invalidSyntax, .unexpectedEOF: break
    default: Issue.record("pattern matching on static codes must still work")
    }
}
