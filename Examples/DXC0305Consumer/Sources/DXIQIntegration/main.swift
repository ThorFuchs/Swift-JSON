// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSON
import JSONPath
import JSONPatch
import JSONSchema
import JSONTransform
import JSONStreaming
import JSONRendering

struct Chunks: AsyncSequence, Sendable {
    typealias Element = JSONByteChunk
    let bytes: [UInt8]
    struct AsyncIterator: AsyncIteratorProtocol {
        var bytes: [UInt8]?
        mutating func next() async throws -> JSONByteChunk? {
            guard let value = bytes else { return nil }
            bytes = nil
            return JSONByteChunk(value)
        }
    }
    func makeAsyncIterator() -> AsyncIterator { AsyncIterator(bytes: bytes) }
}

func run() async throws {
    let input = Data(#"{"0":[null,9007199254740993]}"#.utf8)
    let document = try JSONOperationReport.collecting { statistics in try JSONParser().parseDocument(input, source: "fixture", statistics: &statistics) }.result
    let query = try JSONPathCompiler().compile("$['0'][1,0,1]")
    let matches = try JSONOperationReport.collecting { statistics in try query.evaluate(document.root, statistics: &statistics) }.result
    let exact: JSON = 9007199254740993
    precondition(matches.map(\.value) == [exact, .null, exact])
    for match in matches {
        let pointer = try JSONPointer.fromLocation(match.location)
        let path = try pointer.typedLocation(in: document.root)
        let selected = try document.read { try $0.selecting(location: path).requiredValue() }
        let span = try document.sourceMap?.span(at: path)
        precondition(selected == match.value && path == match.location && span != nil)
    }
    let pointer = try JSONPointer.fromLocation(matches[0].location)
    let patched = try JSONOperationReport.collecting { statistics in try JSONPatch(operations: [.replace(path: pointer, value: 7)])
        .applying(to: document.root, statistics: &statistics) }
    guard case .document(let changed) = patched.result else { fatalError("Expected document") }
    let changedValue = try pointer.resolve(in: changed)
    let originalValue = try pointer.resolve(in: document.root)
    precondition(changedValue == 7 && originalValue == exact)
    let replacement = document.replacingRoot(changed)
    precondition(replacement.sourceMap == nil)
    do {
        _ = try replacement.read { try $0.selecting(location: [.key("0"), .index(1), .key("bad")]) }
        fatalError("Expected wrong-kind failure")
    } catch let error as JSONAccessFailure {
        let privateDiagnostic = try error.structuredDiagnostic()
        let located = try error.structuredDiagnostic(includeLocation: true)
        precondition(privateDiagnostic.typedLocation == nil && located.typedLocation == error.path)
        precondition(located.code == "wrongKind" && located.sourceLocation == nil)
    }
    let schema = try JSONSchemaCompiler().compileRaw(JSON.parse(#"{"type":"array","items":{"type":["integer","null"]}}"#))
    let array = try JSONPointer(parsing: "/0").resolve(in: changed)
    let verdict = try JSONOperationReport.collecting { statistics in try schema.validateDetailed(array, statistics: &statistics) }
    precondition(verdict.result.isValid)
    let invalid = try schema.validateDetailed("wrong kind")
    precondition(!invalid.isValid)
    let transform = try JSONTransformProgram.compile(".[], .[1]")
    let values = try transform.collectComplete(input: array).result.map(\.value)
    precondition(values == [.null, 7, 7])
    let writer = JSONWriter(options: .init(numberStyle: .preserved))
    let text = try JSONOperationReport.collecting { statistics in try writer.writeString(.array(values), statistics: &statistics) }.result
    let completed = try await JSONTopLevelArraySequence(Chunks(bytes: Array(text.utf8)))
        .collectComplete(maximumCount: 3)
    precondition(completed.result == values)
    let html = try JSONHTMLRenderReport.collecting { statistics in try JSONHTMLRenderer(options: .staticSyntax()).renderString(document.root, statistics: &statistics) }
    precondition(html.result.contains("9007199254740993") && !html.result.contains("<script"))
    print("DXIQ integrated workflow PASS")
}

try await run()
