// SPDX-License-Identifier: Apache-2.0
import Benchmark
import Foundation
import JSON
import JSONInspection
import JSONPatch
import JSONPath
import JSONRendering
import JSONSchema

// Swift-JSON's own modules on the feed100 fixture (~54 KB). No competitor offers the
// same operations with the same guarantees, so these run for Swift-JSON alone; the
// library column is "swiftjson" to keep "<operation>.<fixture>.<library>".

private let feedSchema = #"""
{"type":"object","required":["page","posts"],"properties":{"page":{"type":"integer"},"hasMore":{"type":"boolean"},
 "posts":{"type":"array","items":{"type":"object","required":["id","author","text"],"properties":{
  "id":{"type":"integer"},"text":{"type":"string","maxLength":100000},"likes":{"type":"integer","minimum":0},
  "hashtags":{"type":"array","items":{"type":"string"}},
  "author":{"type":"object","properties":{"handle":{"type":"string","pattern":"^user[0-9]+$"},"followers":{"type":"integer"}}}}}}}}
"""#

private func module(_ operation: String, _ body: @escaping @Sendable () throws -> Void) {
    let name = "\(operation).feed100.swiftjson"
    do { try body() } catch { FileHandle.standardError.write(Data("EXCLUDED \(name): \(error)\n".utf8)); return }
    Benchmark(name) { benchmark in
        for _ in benchmark.scaledIterations { try body() }
    }
}

func registerModules() {
    let parser = JSONParser(options: .init(limits: .offline))
    let root = try! parser.parse(try! Foundation.JSONEncoder().encode(Fixtures.feed(posts: 100)))
    let shorter = try! parser.parse(try! Foundation.JSONEncoder().encode(Fixtures.feed(posts: 99)))
    let schemaDocument = try! JSONSchemaDocument(JSONParser().parse(feedSchema))
    let schema = try! JSONSchemaCompiler().compile(schemaDocument)
    let path = try! JSONPathCompiler().compile("$..handle")
    let patch = try! JSONPatch(operations: (0..<50).map {
        JSONPatchOperation.replace(path: try! JSONPointer(parsing: "/posts/\($0)/likes"), value: 1)
    })
    module("render") { blackHole(try JSONHTMLRenderer().render(root)) }
    module("schemaCompile") { blackHole(try JSONSchemaCompiler().compile(schemaDocument)) }
    module("validate") { blackHole(try schema.validate(root, options: .init(limits: .offline))) }
    module("canonical") { blackHole(try JSONCanonicalWriter(limits: .offline).write(root)) }
    module("jsonpath") { blackHole(try JSONPathEvaluator(limits: .offline).evaluate(root, using: path)) }
    module("patch") { blackHole(try patch.applying(to: root, options: .init(limits: .offline))) }
    module("diff") { blackHole(try JSONPatch.difference(from: root, to: shorter)) }
    module("snapshot") {
        blackHole(try JSONStructuralSnapshotBuilder(document: JSONDocument(root: root), limits: .offline).build())
    }
}
