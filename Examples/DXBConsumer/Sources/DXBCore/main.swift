// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSON

let parser = JSONParser()
let legacy = parser.parseWithReport // original inferred method type must still work
let text = #"{"n":9007199254740993,"a":null}"#
let data = Data(text.utf8)
let prior = try legacy(Array(data))
let stringReport = try parser.parseTextWithReport(text)
let dataReport = try parser.parseDataWithReport(data)
let mapped = try JSONOperationReport.collecting { statistics in try parser.parseDocument(data, source: "example", statistics: &statistics) }
precondition(prior.result == stringReport.result && dataReport.result == stringReport.result)
precondition(dataReport.statistics == stringReport.statistics)
precondition(mapped.result.root == prior.result && mapped.result.sourceBytes == data)
precondition(mapped.result.source == "example" && mapped.result.sourceMap != nil)
let writer = JSONWriter(options: .init(numberStyle: .preserved))
let written = try writer.writeStringWithReport(mapped.result.root)
let plain = try writer.writeString(mapped.result.root)
precondition(written.result == plain && written.result.contains("9007199254740993"))
print("DXB Core PASS")
