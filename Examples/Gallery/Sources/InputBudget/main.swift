import Foundation
import JSON

var limits = JSONLimits.balanced
limits[.inputBytes] = 128

let input = try Data(contentsOf: URL(fileURLWithPath: "order.json"))
do {
    _ = try JSONParser(options: .init(limits: limits)).parse(input)
} catch {
    let budget = error.resource!
    print("\(error.code): \(budget.metric) is limited to \(budget.limit),",
          "needs \(budget.attemptedUsage!)")
}
