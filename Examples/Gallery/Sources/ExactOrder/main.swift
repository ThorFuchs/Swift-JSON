import JSON

let order = try JSON.parse(#"{"id": 9007199254740993, "amount": 19.90}"#)

// The value: exact integers and exact decimals.
let id = try order.read { try $0["id"].requiredInteger(as: Int64.self) }
print("id:        \(id)")
print("as Double: \(Int64(Double(id)))")
let price = try JSON.number(parsing: "19.9")
print("19.90 equals 19.9: \(order["amount"] == price)")

// The spelling: normalized by default, or kept from the input.
let normalized = JSONWriter()
let preserved = JSONWriter(options: .init(numberStyle: .preserved))
print("normalized: \(try normalized.writeString(order))")
print("preserved:  \(try preserved.writeString(order))")
