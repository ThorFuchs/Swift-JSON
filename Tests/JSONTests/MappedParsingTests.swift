// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
@testable import JSON

/// `parseDocument` used the byte-at-a-time token machine up to 2.0. Its map builder is kept here, unchanged, as the
/// reference for `JSONMappedValueSink`.
private struct ReferenceSourceMapBuilder {
    private struct Frame { let path: [JSONLocationComponent]; let start: UInt64; var nextIndex = 0; var key: JSONKey?; let object: Bool }
    private var stack: [Frame] = []
    private var entries: [JSONSourceMap.Entry] = []
    private mutating func path(meter: inout JSONWorkMeter) throws -> [JSONLocationComponent] {
        guard !stack.isEmpty else { return [] }
        let index = stack.count - 1
        var path: [JSONLocationComponent] = []
        for component in stack[index].path { try meter.work(); try meter.retain(16); path.append(component) }
        try meter.retain(16)
        if stack[index].object {
            guard let key = stack[index].key else { throw JSONFailure(.syntax, code: .invalidOperation) }
            path.append(.key(key)); stack[index].key = nil
        } else { path.append(.index(stack[index].nextIndex)); stack[index].nextIndex += 1 }
        return path
    }
    private mutating func add(path: [JSONLocationComponent], kind: JSONSourceMap.Entry.Kind, start: UInt64, end: UInt64, meter: inout JSONWorkMeter) throws {
        try meter.charge(.sourceMapEntries); try meter.retain(JSONLogicalWeights.sourceMapEntry)
        entries.append(.init(path: path, kind: kind, span: .init(start: start, end: end)))
    }
    mutating func consume(_ event: JSONMachineEvent, meter: inout JSONWorkMeter) throws {
        try meter.work()
        switch event.kind {
        case .key(let text):
            stack[stack.count - 1].key = try JSONKey(text, meter: &meter)
            var keyPath: [JSONLocationComponent] = []
            for part in stack.last!.path { try meter.work(); try meter.retain(16); keyPath.append(part) }
            try meter.retain(16); keyPath.append(.key(try JSONKey(text, meter: &meter)))
            try add(path: keyPath, kind: .memberKey, start: event.start, end: event.end, meter: &meter)
        case .startObject, .startArray:
            let path = try path(meter: &meter)
            let object: Bool
            if case .startObject = event.kind { object = true } else { object = false }
            try meter.retain(JSONLogicalWeights.frame); stack.append(.init(path: path, start: event.start, object: object))
        case .endObject, .endArray:
            let frame = stack.removeLast(); try meter.release(JSONLogicalWeights.frame)
            try add(path: frame.path, kind: .value, start: frame.start, end: event.end, meter: &meter)
        case .scalar:
            try add(path: path(meter: &meter), kind: .value, start: event.start, end: event.end, meter: &meter)
        }
    }
    func finish() -> JSONSourceMap { .init(entries: entries) }
}

private func referenceParse(_ bytes: [UInt8], syntax: JSONSyntax, meter: inout JSONWorkMeter) throws -> (root: JSON, map: JSONSourceMap) {
    // The whole input is admitted first, as `parse` and its reference do.
    try meter.require(.inputBytes, UInt64(bytes.count))
    var machine = JSONTokenMachine(syntax: syntax), assembler = JSONValueAssembler(), mapping = ReferenceSourceMapBuilder(), index = 0
    var result: JSON?
    while index < bytes.count {
        if let event = try machine.next(in: bytes, index: &index, meter: &meter) {
            try mapping.consume(event, meter: &meter)
            if let value = try assembler.consume(event, meter: &meter) { result = value }
        }
    }
    while machine.state != .finished {
        if let event = try machine.finish(meter: &meter) {
            try mapping.consume(event, meter: &meter)
            if let value = try assembler.consume(event, meter: &meter) { result = value }
        }
    }
    // The copy of the source bytes that the document owns.
    try meter.work(UInt64(bytes.count)); try meter.retain(UInt64(bytes.count))
    return (try #require(result), mapping.finish())
}

/// Deterministic SplitMix64, so every run checks the same inputs.
private struct SplitMix {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func below(_ n: Int) -> Int { Int(next() % UInt64(n)) }
    mutating func pick<T>(_ items: [T]) -> T { items[below(items.count)] }
}

private func value(_ rng: inout SplitMix, depth: Int, jsonc: Bool) -> String {
    let space = jsonc ? ["", " ", "\n", "/* ü */", "// x\n"] : ["", "", " ", "\n  "]
    func pad(_ text: String, _ rng: inout SplitMix) -> String { rng.pick(space) + text + rng.pick(space) }
    let close = jsonc ? ["", "", ","] : Array(repeating: "", count: 30) + [","]
    switch depth > 5 ? rng.below(3) : rng.below(8) {
    case 0: return "\"" + (0..<rng.below(3)).map { _ in rng.pick(["a", "ü", "𝄞", "\\n", "\\u0041", "\\ud834\\udd1e", "long text here"]) }.joined() + "\""
    case 1: return rng.pick(["0", "-12", "3.25", "1e5", "9007199254740993", "12345678901234567890123", rng.below(12) == 0 ? "01" : "7"])
    case 2: return rng.pick(["true", "false", "null", "[]", "{}"])
    case 3, 4, 5:
        let items = (0..<rng.below(5)).map { _ in pad(value(&rng, depth: depth + 1, jsonc: jsonc), &rng) }
        return "[" + items.joined(separator: ",") + (items.isEmpty ? "" : rng.pick(close)) + "]"
    default:
        let keys = ["a", "b", "0", "é", "e\\u0301", "", "k\\u0041", "x/y~", "c", "d", "e", "f"]
        let first = rng.below(keys.count)
        let members = (0..<rng.below(5)).map { offset -> String in
            // Mostly different keys, sometimes a duplicate.
            let key = keys[rng.below(60) == 0 ? first : (first + offset) % keys.count]
            return pad("\"" + key + "\"", &rng) + ":" + pad(value(&rng, depth: depth + 1, jsonc: jsonc), &rng)
        }
        return "{" + members.joined(separator: ",") + (members.isEmpty ? "" : rng.pick(close)) + "}"
    }
}

private struct Mapped: Equatable {
    let text: [UInt8], paths: [[JSONLocationComponent]], keys: [Bool], spans: [JSONSourceSpan]
    init(_ root: JSON, _ map: JSONSourceMap) throws {
        text = Array(try JSONWriter(options: .init(numberStyle: .preserved)).write(root))
        paths = map.entries.map(\.path); keys = map.entries.map { $0.kind == .memberKey }; spans = map.entries.map(\.span)
    }
}
private enum Outcome: Equatable { case mapped(Mapped), failure(JSONFailure) }

private func outcome(_ limits: JSONLimits, _ body: (inout JSONWorkMeter) throws -> (JSON, JSONSourceMap)) throws -> (Outcome, JSONOperationStatistics?) {
    do {
        var meter = try JSONWorkMeter(limits: limits, domain: .parsing)
        let (root, map) = try body(&meter)
        return (.mapped(try Mapped(root, map)), meter.statistics())
    } catch let failure as JSONFailure { return (.failure(failure), nil) }
}

@Test func mappedParsingMatchesTheTokenMachine() throws {
    var rng = SplitMix(state: 0x50_0C_E3)
    // Ceilings that must fail at the same byte with the same attempted usage. Work and retained bytes are compared below.
    let tight: [JSONResourceMetric] = [.sourceMapEntries, .stringBytes, .keyBytes, .aggregateTextBytes, .numberTokenBytes,
                                       .maxDepth, .arrayItems, .objectMembers, .nodes, .inputBytes]
    var mapped = 0, failed = 0, entries = 0
    for round in 0..<6_000 {
        let jsonc = round % 4 == 0, syntax: JSONSyntax = jsonc ? .jsonc : .strict
        // Scalars alone say little about paths, so most rounds hold several values.
        let root = rng.below(4) == 0 ? value(&rng, depth: 0, jsonc: jsonc)
            : "[" + (0..<4).map { _ in value(&rng, depth: 1, jsonc: jsonc) }.joined(separator: ",") + "]"
        var bytes = Array((rng.pick(["", " ", "\n"]) + root + rng.pick(["", "", "", "", " ", " ", "\n", "x"])).utf8)
        if rng.below(5) == 0 {
            switch rng.below(3) {
            case 0: bytes.remove(at: rng.below(bytes.count))
            case 1: bytes.insert(rng.pick([0x80, 0xC2, 0xFF, 1, 34, 92, 125, 93, 44, 58, 48]), at: rng.below(bytes.count + 1))
            default: bytes.removeLast(rng.below(min(bytes.count, 4)) + 1)
            }
        }
        var limits = JSONLimits.balanced
        if round % 3 == 0 {
            let metric = rng.pick(tight)
            limits[metric] = UInt64(rng.below(metric == .maxDepth ? 4 : 12))
            guard (try? limits.validate()) != nil else { continue }
        }
        let parser = JSONParser(options: .init(limits: limits, syntax: syntax))
        let (expected, before) = try outcome(limits) { meter in
            let result = try referenceParse(bytes, syntax: syntax, meter: &meter)
            return (result.root, result.map)
        }
        let (actual, after) = try outcome(limits) { meter in
            let document = try parser.parseDocument(bytes, source: nil, meter: &meter)
            #expect(document.sourceBytes == Data(bytes))
            return (document.root, try #require(document.sourceMap))
        }
        #expect(actual == expected, "\(String(decoding: bytes, as: UTF8.self))")
        guard actual == expected else { break }
        if let before, let after {
            mapped += 1; entries += Int(after[.sourceMapEntries])
            for metric in tight { #expect(after[metric] == before[metric], "\(metric)") }
            // A document that fitted its budget still fits.
            #expect(after[.workUnits] <= before[.workUnits], "\(String(decoding: bytes, as: UTF8.self))")
            #expect(after.peakLogicalRetainedBytes <= before.peakLogicalRetainedBytes, "\(String(decoding: bytes, as: UTF8.self))")
        } else { failed += 1 }
    }
    #expect(mapped > 2_000 && failed > 2_000 && entries > 20_000, "\(mapped) \(failed) \(entries)")
}

@Test func theWholeDocumentStaysInsideTheOldBudget() throws {
    let rows = (0..<300).map { #"{"id":"r\#($0)","n":\#($0),"tags":["a","b"],"at":{"x":1.50}}"# }
    let bytes = Array(("[" + rows.joined(separator: ",\n") + "]").utf8)
    var before = try JSONWorkMeter(limits: .balanced, domain: .parsing)
    _ = try referenceParse(bytes, syntax: .strict, meter: &before)
    var after = try JSONWorkMeter(limits: .balanced, domain: .parsing)
    _ = try JSONParser().parseDocument(bytes, source: nil, meter: &after)
    #expect(after.statistics()[.workUnits] <= before.statistics()[.workUnits])
    #expect(after.statistics().peakLogicalRetainedBytes <= before.statistics().peakLogicalRetainedBytes)
}
