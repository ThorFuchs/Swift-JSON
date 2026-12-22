import Foundation
import JSON
import JSONSchema

func load(_ name: String) throws -> JSON {
    try JSON.parse(Data(contentsOf: URL(fileURLWithPath: name)))
}

let document = try JSONSchemaDocument(load("order.schema.json"))
let schema = try JSONSchemaCompiler().compile(document)
let validator = JSONSchemaValidator(options: .init(output: .basic))
let order = try load("invalid-order.json")
let result = try validator.validate(order, against: schema)

print("valid: \(result.isValid)")
for issue in result.issues {
    print("\(issue.instanceLocation) fails \(issue.keyword.string)")
}
