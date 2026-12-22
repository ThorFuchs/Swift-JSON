import Foundation
import JSON
import JSONSchema

func load(_ name: String) throws -> JSON {
    try JSON.parse(Data(contentsOf: URL(fileURLWithPath: name)))
}

let document = try JSONSchemaDocument(load("order.schema.json"))
let schema = try JSONSchemaCompiler().compile(document)
let order = try load("order.json")
let result = try JSONSchemaValidator().validate(order, against: schema)
print("valid: \(result.isValid)")
