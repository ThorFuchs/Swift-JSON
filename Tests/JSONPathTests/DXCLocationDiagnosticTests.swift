// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSON
import JSONPath
import Testing

@Test func dxcQueryLocationsRetainOccurrenceAndSourceSemantics() throws {
    let doc = try JSONParser().parseDocument(Data(#"{"0":[null,42]}"#.utf8))
    let plan = try JSONPathCompiler().compile("$['0'][0,0,1]")
    let matches = try plan.evaluate(doc.root)
    #expect(matches.count == 3 && matches[0].location == matches[1].location)
    #expect(matches[0].location == [.key("0"), .index(0)])
    for match in matches {
        let pointer = try JSONPointer.fromLocation(match.location)
        #expect(try pointer.typedLocation(in: doc.root) == match.location)
        #expect(try doc.read { try $0.selecting(location: match.location).requiredValue() } == match.value)
        #expect(try doc.sourceMap?.span(at: match.location) != nil)
        #expect(doc.replacingRoot(doc.root).sourceMap == nil)
    }
}

@Test func dxcQueryCompilationDiagnosticKeepsOffsetSeparate() throws {
    do {
        _ = try JSONPathCompiler().compile("$[")
        Issue.record("Expected malformed JSONPath refusal")
    } catch let error as JSONPathCompilationFailure {
        let d = try error.structuredDiagnostic(includeLocation: true)
        #expect(d.family == "JSONPathCompilationFailure" && d.code == error.reason.rawValue)
        #expect(d.byteOffset == error.byteOffset && d.sourceLocation == nil && d.typedLocation == nil)
        #expect(try error.structuredDiagnostic().byteOffset == nil)
    }
}
