// SPDX-License-Identifier: Apache-2.0
/// Complete-buffer parser: the same strict grammar, failures and limits as
/// `JSONTokenMachine` + `JSONValueAssembler`, without their per-byte state machine.
///
/// The streaming adapters still feed bytes one at a time through the token machine.
/// For a whole document in memory this parser lexes each token with tight loops over
/// the buffer, charges the meter once per token run instead of once per byte, and
/// hands each finished token to a sink: `JSONValueSink` builds `JSON` values (each
/// object's exact-key index serves both duplicate detection and the finished object),
/// `JSONMappedValueSink` adds the source span of every value and key, and `JSONTapeSink`
/// writes a flat `JSONTape` for Codable decoding.
///
/// Parity rules with the token machine, which the differential tests check:
/// - A token is lexed completely before the grammar judges it, so lexical and
///   resource failures inside a token win over a misplaced token.
/// - Per-byte ceilings (`stringBytes`/`keyBytes`, `aggregateTextBytes`,
///   `numberTokenBytes`, `retainedBytes`) fail at the same byte: runs are charged in
///   bulk only up to the smallest headroom, and the remainder is charged byte by byte.
/// - Failure codes and byte offsets are the token machine's.
/// Work units are charged per token and run, so reported `workUnits` are lower.
package struct JSONBufferParser<Sink: JSONBufferSink>: ~Copyable {
    private typealias Frame = JSONBufferParserFrame
    private typealias Expectation = JSONBufferParserFrame.Expectation

    private var lexer: JSONBufferLexer
    private var bytes: [UInt8] { lexer.bytes }
    private var syntax: JSONSyntax { lexer.syntax }
    private var frames: [Frame] = []
    private var rootStarted = false
    private var finished = false
    private var sink: Sink

    package init(_ bytes: [UInt8], syntax: JSONSyntax = .strict, interoperability: JSONInteroperability = .unrestricted, sink: Sink) {
        lexer = JSONBufferLexer(bytes, syntax: syntax, interoperability: interoperability); self.sink = sink
    }

    package consuming func parse(meter: inout JSONWorkMeter) throws -> Sink.Output {
        try meter.require(.inputBytes, UInt64(bytes.count))
        try meter.charge(.inputBytes, UInt64(bytes.count))
        try meter.work(UInt64(bytes.count))
        // Lex and accept in one step: a payload-carrying token value would be built
        // and destroyed per token (an outlined multi-payload enum destroy).
        while try step(meter: &meter) {}
        try meter.checkpoint()
        guard finished && frames.isEmpty else {
            throw JSONFailure(.syntax, code: .unexpectedEOF, location: .init(byteOffset: UInt64(bytes.count)))
        }
        return sink.finish(bytes)
    }

    // MARK: Grammar (mirrors JSONTokenMachine.accept and JSONValueAssembler)

    private var expectingKey: Bool {
        guard let expectation = frames.last?.expectation else { return false }
        return expectation == .objectFirstKey || expectation == .objectKey
    }
    private func failure(_ start: UInt64, _ code: JSONFailure.Code = .invalidSyntax) -> JSONFailure {
        .init(.syntax, code: code, location: .init(byteOffset: start))
    }
    private mutating func beginValue(_ start: UInt64, meter: inout JSONWorkMeter) throws {
        if frames.isEmpty {
            guard !rootStarted else { throw failure(start, .trailingData) }
            rootStarted = true
        } else {
            let last = frames.count - 1
            switch frames[last].expectation {
            case .objectValue: frames[last].expectation = .objectEnd
            case .arrayFirstValue, .arrayValue:
                frames[last].count = try meter.adding(.arrayItems, frames[last].count, 1)
                frames[last].expectation = .arrayEnd
            default: throw failure(start)
            }
        }
        try meter.charge(.nodes)
        if meter.isStreaming { try meter.charge(.totalScannedNodes) }
    }
    /// The slot a finished value takes in its parent: one member or array slot.
    private mutating func place(meter: inout JSONWorkMeter) throws {
        guard let parent = frames.last else { finished = true; return }
        try meter.retain(parent.object ? JSONLogicalWeights.member : JSONLogicalWeights.arraySlot)
    }
    private mutating func scalar(_ start: UInt64, meter: inout JSONWorkMeter) throws {
        try beginValue(start, meter: &meter)
        if frames.isEmpty { try lexer.interoperability.admitScalarRoot(at: start) }
        try meter.retain(JSONLogicalWeights.node)
        try place(meter: &meter)
    }
    private mutating func punctuation(_ byte: UInt8, start: UInt64, meter: inout JSONWorkMeter) throws {
        switch byte {
        case 44: // comma
            guard !frames.isEmpty else { throw failure(start) }
            let last = frames.count - 1
            switch frames[last].expectation {
            case .objectEnd: frames[last].expectation = .objectKey
            case .arrayEnd: frames[last].expectation = .arrayValue
            default: throw failure(start)
            }
        case 58: // colon
            guard frames.last?.expectation == .colon else { throw failure(start) }
            frames[frames.count - 1].expectation = .objectValue
        case 125, 93: // right object, right array
            guard let frame = frames.last else { throw failure(start) }
            let object = byte == 125
            // A trailing comma leaves objectKey/arrayValue, reachable only after a comma.
            if object {
                guard frame.expectation == .objectFirstKey || frame.expectation == .objectEnd
                        || (syntax.allowsTrailingCommas && frame.expectation == .objectKey) else { throw failure(start) }
            } else {
                guard frame.expectation == .arrayFirstValue || frame.expectation == .arrayEnd
                        || (syntax.allowsTrailingCommas && frame.expectation == .arrayValue) else { throw failure(start) }
            }
            frames.removeLast(); try meter.release(JSONLogicalWeights.frame)
            try place(meter: &meter)
            try sink.close(object: object, meter: &meter)
        default: // left object, left array
            try beginValue(start, meter: &meter)
            try meter.require(.maxDepth, UInt64(frames.count) + 1)
            try meter.retain(JSONLogicalWeights.frame)
            try meter.retain(JSONLogicalWeights.node)
            let object = byte == 123
            frames.append(Frame(object: object, expectation: object ? .objectFirstKey : .arrayFirstValue))
            try sink.open(object: object, meter: &meter)
        }
    }
    private mutating func acceptString(_ text: JSONBufferText, key: Bool, start: UInt64, meter: inout JSONWorkMeter) throws {
        if key {
            let last = frames.count - 1
            guard try sink.key(text, in: bytes, meter: &meter) else { throw failure(start, .duplicateKey) }
            frames[last].count = try meter.adding(.objectMembers, frames[last].count, 1)
            frames[last].expectation = .colon
        } else {
            try scalar(start, meter: &meter); try sink.string(text, in: bytes, meter: &meter)
        }
    }

    // MARK: Lexing (JSONBufferLexer)

    /// Lexes the next token completely, then lets the grammar judge it.
    /// Returns false at the end of the input.
    private mutating func step(meter: inout JSONWorkMeter) throws -> Bool {
        guard try lexer.skipTrivia() else { return false }
        let start = lexer.index, byte = bytes[start]
        try meter.work()
        switch byte {
        case 123, 125, 91, 93, 58, 44:
            lexer.index += 1; sink.token(start..<lexer.index)
            try punctuation(byte, start: UInt64(start), meter: &meter)
        case 34:
            lexer.index += 1
            let key = expectingKey
            let text = try lexer.string(key: key, meter: &meter)
            sink.token(start..<lexer.index)
            try acceptString(text, key: key, start: UInt64(start), meter: &meter)
        case 45, 48...57:
            let (storage, range) = try lexer.number(meter: &meter)
            sink.token(start..<lexer.index)
            try scalar(UInt64(start), meter: &meter); try sink.number(storage, range: range, in: bytes, meter: &meter)
        case 116:
            try lexer.literal([116, 114, 117, 101])
            sink.token(start..<lexer.index)
            try scalar(UInt64(start), meter: &meter); try sink.boolean(true, meter: &meter)
        case 102:
            try lexer.literal([102, 97, 108, 115, 101])
            sink.token(start..<lexer.index)
            try scalar(UInt64(start), meter: &meter); try sink.boolean(false, meter: &meter)
        case 110:
            try lexer.literal([110, 117, 108, 108])
            sink.token(start..<lexer.index)
            try scalar(UInt64(start), meter: &meter); try sink.null(meter: &meter)
        default: throw lexer.failure(at: start)
        }
        return true
    }
}

// The parser's own value types live outside the generic parser: nested in it they
// would be generic over the sink, and their outlined copies and destroys would look
// up type metadata at run time for every token.
private struct JSONBufferParserFrame {
    enum Expectation { case objectFirstKey, objectKey, colon, objectValue, objectEnd, arrayFirstValue, arrayValue, arrayEnd }
    var object: Bool
    var expectation: Expectation
    var count: UInt64 = 0
}
