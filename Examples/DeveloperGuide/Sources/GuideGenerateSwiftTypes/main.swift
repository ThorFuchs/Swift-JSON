// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONSchema
import JSONCodeGen

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
let records = try JSONParser().parse(#"[{"id":1,"first_name":"Ada"},{"id":2,"first_name":null,"tags":["x"]}]"#).arrayValue ?? []
let schema = try JSONSchemaInference.infer(from: records)
let source = try JSONSwiftGenerator(options: .init(rootName: "User")).source(for: schema)
try expect(source.contains("struct User: Codable, Hashable, Sendable {"))
try expect(source.contains("var id: Int\n") && source.contains("var firstName: String?\n") && source.contains("var tags: [String]?\n"))
try expect(source.contains(#"case firstName = "first_name""#))
print("DX-A generate-swift-types PASS")
