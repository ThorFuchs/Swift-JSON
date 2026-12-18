# Complete operations and explicit policies

These APIs shipped in 1.12.0 and are available in 1.12.1; they are not in published 1.11.0.

## Complete transform collection

Retain all ordered outputs under the invocation limits. Provider effects are not rolled back; a late error never returns a successful partial collection.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONTransform

let plan = try JSONTransformProgram.compile(".[], .[0]")
let report = try plan.collectComplete(input: try JSON.parse("[1,null]"))
precondition(report.result.map(\.value) == [1, .null, 1])
print("DXC03 Transform PASS")
```

## Complete stream collection

Use a caller-selected finite count in addition to the existing streaming limits. The stream is exhausted and its final framing checked before a successful return. Already collected records remain charged. Use the existing pull APIs for incremental results, RFC 7464 recovery or located results.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONStreaming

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
    let records = try await NDJSONValueSequence(Chunks(bytes: Array("1\nnull".utf8)))
        .collectComplete(maximumCount: 2)
    let array = try await JSONTopLevelArraySequence(Chunks(bytes: Array("[1,null]".utf8)))
        .collectComplete(maximumCount: 2)
    precondition(records.result == [1, .null] && array.result == records.result)
    print("DXC03 Streaming PASS")
}
try await run()
```

## Explicit rendering presets

The static syntax preset explicitly selects complete, formatted, script-free output without activated links or optional previews. The interactive preset is equivalent to the existing base options. Both preserve supplied finite limits and title/theme choices; neither changes existing defaults.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONRendering

let input = try JSON.parse("[9007199254740993,null]")
let staticHTML = try JSONHTMLRenderReport.collecting { statistics in try JSONHTMLRenderer(options: .staticSyntax()).renderString(input, statistics: &statistics) }
let interactive = try JSONHTMLRenderReport.collecting { statistics in try JSONHTMLRenderer(options: .interactiveInspection()).renderString(input, statistics: &statistics) }
let ordinary = try JSONHTMLRenderReport.collecting { statistics in try JSONHTMLRenderer(options: .init()).renderString(input, statistics: &statistics) }
precondition(staticHTML.result.contains("9007199254740993"))
precondition(!staticHTML.result.contains("<script"))
precondition(interactive.result == ordinary.result && interactive.statistics == ordinary.statistics)
print("DXC04 HTML PASS")
```
