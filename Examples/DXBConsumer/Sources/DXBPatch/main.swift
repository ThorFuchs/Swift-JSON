// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONPatch

let patch = try JSONPatch(operations: [.remove(path: JSONPointer(parsing: ""))])
let old = patch.applyingWithReport // old inferred method type must still work
let prior = try old(.document(.null), .init())
let report = try patch.applyingDocumentWithReport(to: .null)
precondition(report.result == .removed && report.statistics == prior.statistics)
let empty = try JSONPatch(operations: [])
let present = try empty.applyingDocumentWithReport(to: .null)
precondition(present.result == .document(.null))
print("DXB Patch PASS")
