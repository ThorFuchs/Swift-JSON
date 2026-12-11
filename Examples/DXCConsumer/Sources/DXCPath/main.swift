// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSON
import JSONPath

let document = try JSONParser().parseDocument(Data(#"{"0":[null,42]}"#.utf8))
let query = try JSONPathCompiler().compile("$['0'][0,0,1]")
let matches = try query.evaluate(document.root)
precondition(matches.count == 3 && matches[0].location == matches[1].location)
for match in matches {
    let value = try document.read { try $0.selecting(location: match.location).requiredValue() }
    let span = try document.sourceMap?.span(at: match.location)
    let pointer = try JSONPointer.fromLocation(match.location)
    let path = try pointer.typedLocation(in: document.root)
    precondition(value == match.value && span != nil && path == match.location)
}
precondition(document.replacingRoot(document.root).sourceMap == nil)
do {
    _ = try JSONPathCompiler().compile("$[")
    fatalError("Expected invalid query")
} catch let error as JSONPathCompilationFailure {
    let d = try error.structuredDiagnostic(includeLocation: true)
    precondition(d.byteOffset == error.byteOffset && d.sourceLocation == nil)
}
print("DXC Path PASS")
