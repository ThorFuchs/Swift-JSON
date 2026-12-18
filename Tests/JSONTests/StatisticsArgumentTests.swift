// SPDX-License-Identifier: Apache-2.0
import JSON
import Testing

@Test func statisticsArgumentMatchesCollectedReport() throws {
    let value: JSON = ["items": [1, 2, 3]]
    var statistics = JSONOperationStatistics()
    #expect(statistics[.workUnits] == 0)
    let count = try value.read(statistics: &statistics) { try $0["items"].requiredArray().count }
    #expect(count == 3)
    #expect(statistics[.workUnits] > 0)
    let report = try JSONOperationReport.collecting { statistics in
        try value.read(statistics: &statistics) { try $0["items"].requiredArray().count }
    }
    #expect(report.result == 3 && report.statistics == statistics)
    var untouched = JSONOperationStatistics()
    #expect(throws: (any Error).self) {
        try value.read(statistics: &untouched) { try $0["missing"].requiredArray().count }
    }
    #expect(untouched == JSONOperationStatistics())
}
