import Foundation
import JSON
import JSONPath

let order = try JSON.parse(Data(contentsOf: URL(fileURLWithPath: "order.json")))
let query = try JSONPathCompiler().compile("$.items[?@.price < 5].sku")

// Every evaluation has a finite budget; this one is tighter than the default.
var limits = JSONLimits.conservative
limits[.workUnits] = 10_000

for match in try query.evaluate(order, limits: limits) {
    print("\(match.normalizedPath) = \(match.value)")
}
