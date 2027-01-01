// SPDX-License-Identifier: Apache-2.0
// Canonical executable recipes for the separate Swift-JSON-Macros package.
import JSONMacros
import JSONPathMacros
import JSONSchemaMacros

struct RecipeFailure: Error { let id: String }
func check(_ id: String, _ condition: Bool) throws {
    guard condition else { throw RecipeFailure(id: id) }
    print("KIT_CHECK \(id) passed")
}

/// One line of an order.
@JSONSchema @JSONCodable
struct OrderLine: Equatable {
    var sku: String
    /// How many to send.
    @JSONConstraint(.minimum(1)) var quantity: Int
    @JSONName("unit_price") var unitPrice: JSONNumber
    var note: String?
}

// RECIPE macro-model
func macroModel() throws {
    let bytes = Array(#"{"sku":"A-1","quantity":2,"unit_price":19.90,"extra":true}"#.utf8)
    let line = try JSONParser().decode(OrderLine.self, from: bytes)
    try check("macro-decode", line == OrderLine(sku: "A-1", quantity: 2, unitPrice: JSONNumber(parsing: "19.9"), note: nil))
    let written = String(decoding: try JSONWriter().encode(line), as: UTF8.self)
    try check("macro-encode", written == #"{"sku":"A-1","quantity":2,"unit_price":19.9}"#) // nil is left out.
    var strict = JSONCodingOptions()
    strict.unknownMembers = .reject
    do {
        _ = try JSONParser().decode(OrderLine.self, from: bytes, coding: strict)
        throw RecipeFailure(id: "macro-unknown-accepted")
    } catch is DecodingError { try check("macro-unknown-rejected", true) }
    do {
        _ = try JSONParser().decode(OrderLine.self, from: Array(#"{"sku":"A-1"}"#.utf8))
        throw RecipeFailure(id: "macro-missing-accepted")
    } catch DecodingError.keyNotFound(let key, _) { try check("macro-missing", key.stringValue == "quantity") }
}

// RECIPE macro-literals
func macroLiterals() throws {
    let order = #json("""
        {"items": [{"sku": "A-100", "price": 4.95}, {"sku": "B-200", "price": 12}]}
        """) // A mistake in the text or the query stops the build.
    let cheap = #jsonPath("$.items[?@.price < 5].sku")
    try check("macro-json-path", cheap.evaluate(order).map(\.value) == ["A-100"])
    let commented = #json(#"{"theme": "dark", /* JSONC */ }"#, syntax: .jsonc)
    try check("macro-jsonc", commented == ["theme": "dark"])
}

// RECIPE macro-schema
func macroSchema() throws {
    let document = try OrderLine.jsonSchemaDocument()
    try check("macro-required", document.raw["required"] == ["sku", "quantity", "unit_price"])
    try check("macro-description", document.raw[pointer: "/properties/quantity/description"] == "How many to send.")
    let plan = try JSONSchemaCompiler().compile(document)
    let line = try OrderLine(sku: "A-1", quantity: 2, unitPrice: JSONNumber(parsing: "19.9"), note: nil)
    try check("macro-schema-valid", plan.validate(JSON.parse(JSONWriter().encode(line))).isValid)
    try check("macro-schema-invalid", !plan.validate(["sku": "A-1", "quantity": 0, "unit_price": 1]).isValid)
}

@main struct MacrosConsumer {
    static func main() throws {
        try macroModel()
        try macroLiterals()
        try macroSchema()
        print("KIT_MACRO_RECIPES passed recipes=3 libraries=3")
    }
}
