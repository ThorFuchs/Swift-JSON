import Foundation
import JSON
import JSONPatch

func load(_ name: String) throws -> JSON {
    try JSON.parse(Data(contentsOf: URL(fileURLWithPath: name)))
}

let order = try load("order.json")
let patch = try JSONPatch(json: load("stale.patch.json"))

do {
    _ = try patch.applying(to: order)
} catch {
    print("rejected: \(error.category), \(error.code)")
}
print("currency is still \(order["currency"]!)")
