import Foundation
import JSON
import JSONPatch

func load(_ name: String) throws -> JSON {
    try JSON.parse(Data(contentsOf: URL(fileURLWithPath: name)))
}

let order = try load("order.json")
let patch = try JSONPatch(json: load("order.patch.json"))

if case .document(let updated) = try patch.applying(to: order) {
    print("amount:   \(order["amount"]!) -> \(updated["amount"]!)")
    let quantity: JSONPointer = "/items/0/quantity"
    try print("quantity: \(quantity.resolve(in: order)) -> \(quantity.resolve(in: updated))")
}
