// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSON

let document = try JSONParser().parseDocument(Data(#"{"0":[null]}"#.utf8))
let location: [JSONLocationComponent] = [.key("0"), .index(0)]
let pointer = try JSONPointer.fromLocation(location)
let resolved = try pointer.typedLocation(in: document.root)
let value = try document.read { try $0.selecting(location: location).requiredValue() }
precondition(pointer.string == "/0/0" && resolved == location && value == .null)
do {
    _ = try document.read { try $0.selecting(location: location + [.key("missing")]) }
    fatalError("Expected wrong-kind failure")
} catch let error as JSONAccessFailure {
    let brief = try JSONStructuredDiagnostic.classify(error)
    let located = try error.structuredDiagnostic(includeLocation: true)
    precondition(brief.typedLocation == nil && located.typedLocation == error.path)
    precondition(located.family == "JSONAccessFailure" && located.code == "wrongKind")
    precondition(JSONDiagnostic(error).failure == error.cause)
}
print("DXC Core PASS")
