// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONPatch

let patch = try JSONPatch(operations: [.remove(path: JSONPointer(parsing: ""))])
let prior = try JSONOperationReport.collecting { statistics in
    try patch.applying(to: JSONPatchResult.document(.null), options: .init(), statistics: &statistics)
}
let report = try JSONOperationReport.collecting { statistics in try patch.applying(to: .null, statistics: &statistics) }
precondition(report.result == .removed && report.statistics == prior.statistics)
let empty = try JSONPatch(operations: [])
let present = try JSONOperationReport.collecting { statistics in try empty.applying(to: .null, statistics: &statistics) }
precondition(present.result == .document(.null))
print("DXB Patch PASS")
