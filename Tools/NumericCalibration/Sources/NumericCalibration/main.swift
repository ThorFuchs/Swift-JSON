// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSON

// Authored finite calibration inputs, not an alternate parser or a benchmark.
// Output uses Foundation Codable only for the qualification receipt.
enum Workload: String, CaseIterable {
    case integers, decimals, scatter, timeSeries
    func item(_ i: Int) -> String {
        switch self {
        case .integers: return String(i)
        case .decimals: return "\(i).25"
        case .scatter:
            return "[\(i),\(i * 3 / 2).\(i % 2 == 0 ? "123456" : "623456")]"
        case .timeSeries: return "[\(1_700_000_000 + i),\(i).001]"
        }
    }
    func document(_ count: Int) -> String {
        "[" + (0..<count).map(item).joined(separator: ",") + "]"
    }
}
struct Observation: Encodable {
    let items: Int, bytes: Int, admitted: Bool
    var numericWork: UInt64? = nil, work: UInt64? = nil, logicalPeak: UInt64? = nil
    var refusedMetric: String? = nil, refusedLimit: UInt64? = nil, attemptedUsage: UInt64? = nil
}
struct Cell: Encodable {
    let workload: String, policy: String, maximumItems: Int
    let numericLimit: UInt64, workLimit: UInt64
    let admitted: Observation, adjacentRefusal: Observation?
    let observations: [Observation]
}
enum CalibrationFailure: Error { case arguments, unexpectedOutcome }

func observe(_ workload: Workload, count: Int, limits: JSONLimits) throws -> Observation {
    let text = workload.document(count)
    do {
        let result = try JSONOperationReport.collecting { statistics in try JSONParser(options: .init(limits: limits)).parseText(text, statistics: &statistics) }
        guard result.result.arrayValue?.count == count else { throw CalibrationFailure.unexpectedOutcome }
        return Observation(items: count, bytes: text.utf8.count, admitted: true,
                           numericWork: result.statistics[.numericWorkUnits], work: result.statistics[.workUnits],
                           logicalPeak: result.statistics.peakLogicalRetainedBytes)
    } catch let failure as JSONFailure {
        guard failure.category == .resource, failure.code == .limitExceeded,
              let resource = failure.resource else { throw failure }
        return Observation(items: count, bytes: text.utf8.count, admitted: false,
                           refusedMetric: resource.metric.rawValue, refusedLimit: resource.limit,
                           attemptedUsage: resource.attemptedUsage)
    }
}
func calibrate(_ workload: Workload, policy: String, limits: JSONLimits, maximum: Int) throws -> Cell {
    var observations: [Observation] = []
    func record(_ count: Int) throws -> Observation {
        let result = try observe(workload, count: count, limits: limits)
        observations.append(result); return result
    }
    var low = try record(0)
    guard low.admitted else { throw CalibrationFailure.unexpectedOutcome }
    let top = try record(maximum)
    var refusal: Observation? = nil
    if top.admitted { low = top }
    else {
        var high = top
        while high.items - low.items > 1 {
            let mid = try record(low.items + (high.items - low.items) / 2)
            if mid.admitted { low = mid } else { high = mid }
        }
        refusal = high
    }
    return Cell(workload: workload.rawValue, policy: policy, maximumItems: maximum,
                numericLimit: limits[.numericWorkUnits], workLimit: limits[.workUnits],
                admitted: low, adjacentRefusal: refusal, observations: observations)
}
let arguments = Array(CommandLine.arguments.dropFirst())
let maximum: Int
if arguments.isEmpty { maximum = 60_000 }
else if arguments.count == 2, arguments[0] == "--maximum-items", let n = Int(arguments[1]), (1...60_000).contains(n) { maximum = n }
else { throw CalibrationFailure.arguments }
var tuned = JSONLimits.balanced
for metric in [JSONResourceMetric.numericWorkUnits, .workUnits] { tuned[metric] = JSONLimits.offline[metric] }
var cells: [Cell] = []
for workload in Workload.allCases {
    for (policy, limits) in [("balanced", JSONLimits.balanced), ("balanced-tuned-work", tuned)] {
        cells.append(try calibrate(workload, policy: policy, limits: limits, maximum: maximum))
    }
}
let encoder = Foundation.JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
try FileHandle.standardOutput.write(contentsOf: encoder.encode(cells) + Data([10]))
