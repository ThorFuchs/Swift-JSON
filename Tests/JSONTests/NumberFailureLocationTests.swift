// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import JSON

@Test(arguments: [
    (#"01"#, UInt64(0)),
    (#"{"a": 01}"#, 6),
    (#"[1, -]"#, 4),
    (#"[1.]"#, 1),
    (#"{"a": 1e}"#, 6),
    ("{\"\u{1F600}\": -01}", 9),
])
func invalidNumberLocatesTheTokenStart(_ text: String, offset: UInt64) throws {
    for parse in [{ try JSON.parse(text) }, { try JSONParser().parseDocument(Data(text.utf8)).root }] {
        do {
            _ = try parse()
            Issue.record("Accepted \(text)")
        } catch let failure as JSONFailure {
            #expect(failure.category == .syntax && failure.code == .invalidNumber && failure.resource == nil)
            #expect(failure.location?.byteOffset == offset, "\(text)")
        }
    }
}

@Test func numberParsingAloneStillHasNoLocation() {
    do {
        _ = try JSONNumber(parsing: "01")
        Issue.record("Accepted 01")
    } catch let failure as JSONFailure {
        #expect(failure.code == .invalidNumber && failure.location == nil)
    } catch {
        Issue.record("Unexpected \(error)")
    }
}
