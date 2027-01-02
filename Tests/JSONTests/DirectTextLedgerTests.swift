// SPDX-License-Identifier: Apache-2.0
import Testing
@testable import JSON

/// Probe the lexer directly, before JSONParser's syntax-error fallback can
/// hide differences in the fast path's resource failure or charge ordering.
private struct DirectTextLedgerSnapshot: Equatable {
    let value: String?
    let failure: JSONFailure?
    let index: Int
    let counters: [UInt64]
    let peak: UInt64
}

private func directTextSnapshot(_ text: String, key: Bool, fast: Bool,
                                limits: JSONLimits) throws -> DirectTextLedgerSnapshot {
    let bytes = Array(("\"" + text + "\"").utf8)
    var lexer = JSONBufferLexer(bytes)
    var meter = try JSONWorkMeter(limits: limits, domain: .coding)
    var value: String?, failure: JSONFailure?
    func ordinary(_ lexer: inout JSONBufferLexer, _ meter: inout JSONWorkMeter) throws -> String {
        try meter.work(); lexer.index += 1
        let token = try lexer.string(key: key, meter: &meter)
        if key { try meter.work(UInt64(token.decoded?.count ?? token.range.count)) }
        return token.string(in: lexer.bytes)
    }
    do {
        if fast && key {
            if try lexer.expectedKey(bytes, meter: &meter) { value = text }
            else { value = try ordinary(&lexer, &meter) }
        } else if fast {
            if let made = try lexer.plainString(meter: &meter) { value = made }
            else { value = try ordinary(&lexer, &meter) }
        } else {
            value = try ordinary(&lexer, &meter)
        }
    } catch let error as JSONFailure {
        failure = error
    } catch {
        Issue.record("Unexpected non-JSONFailure: \(error)")
    }
    let report = meter.statistics()
    return .init(value: value, failure: failure, index: lexer.index,
                 counters: JSONResourceMetric.allCases.map { report[$0] },
                 peak: report.peakLogicalRetainedBytes)
}

@Test func directPlainTextPreservesExactLexerFailureAndLedger() throws {
    // Includes no text, ASCII, multibyte and a token that crosses the
    // deliberately small cancellation quantum and must take the ordinary path.
    for text in ["", "abc", "größe🦊", String(repeating: "x", count: 33)] {
        let n = UInt64(text.utf8.count)
        for key in [false, true] {
            var roomy = JSONLimits.offline
            roomy[.cancellationQuantum] = 8
            func compare(_ limits: JSONLimits, _ label: String) throws {
                let plain = try directTextSnapshot(text, key: key, fast: true, limits: limits)
                let old = try directTextSnapshot(text, key: key, fast: false, limits: limits)
                #expect(plain == old, "\(label), key=\(key), bytes=\(n)")
            }
            try compare(roomy, "roomy")
            for metric: JSONResourceMetric in [.workUnits, .retainedBytes, .aggregateTextBytes,
                                               key ? .keyBytes : .stringBytes] {
                for ceiling in 0...(2 * n + 3) {
                    var limits = roomy
                    limits[metric] = ceiling
                    try compare(limits, "\(metric)=\(ceiling)")
                }
            }
            // Two ceilings can bind at once. The first failure's complete
            // identity, including attemptedUsage, must still be identical.
            for work in 0...(n + 1) {
                var limits = roomy
                limits[.workUnits] = work
                limits[.retainedBytes] = n
                try compare(limits, "combined work/retention")
            }
        }
    }
}

@Test func directPlainTextStillUsesTheFastPathsForShortTokens() throws {
    let bytes = Array("\"größe\"".utf8)
    var plain = JSONBufferLexer(bytes)
    var plainMeter = try JSONWorkMeter(limits: .offline, domain: .coding)
    #expect(try plain.plainString(meter: &plainMeter) == "größe")
    #expect(plain.index == bytes.count)
    var key = JSONBufferLexer(bytes)
    var keyMeter = try JSONWorkMeter(limits: .offline, domain: .coding)
    #expect(try key.expectedKey(bytes, meter: &keyMeter))
    #expect(key.index == bytes.count)
}
