// SPDX-License-Identifier: Apache-2.0
import Testing
import Foundation
@testable import JSON

// Models written on both paths. The JSONEncodable conformances have the shape that
// `@JSONCodable` generates: declaration order, nil optionals left out.
private struct EMItem: Codable, Equatable, JSONEncodable {
    var name: String
    var score: Double
    var count: Int?
    var tags: [String]
    var extra: [String: Int]?
    var raw: JSON?
    var exact: JSONNumber?
    var when: Date?
    var blob: Data?
    var amount: Decimal?
    var legacy: EMLegacy?

    static let fields = JSONFieldTable(["name", "score", "count", "tags", "extra", "raw", "exact", "when", "blob", "amount", "legacy\n\"q\""])
    func encode(to emitter: inout JSONEmitter) throws {
        try emitter.beginObject()
        try emitter.writeKey(0, in: Self.fields); try emitter.encode(name)
        try emitter.writeKey(1, in: Self.fields); try emitter.encode(score)
        if let count { try emitter.writeKey(2, in: Self.fields); try emitter.encode(count) }
        try emitter.writeKey(3, in: Self.fields); try emitter.encode(tags)
        if let extra { try emitter.writeKey(4, in: Self.fields); try emitter.encode(extra) }
        if let raw { try emitter.writeKey(5, in: Self.fields); try emitter.encode(raw) }
        if let exact { try emitter.writeKey(6, in: Self.fields); try emitter.encode(exact) }
        if let when { try emitter.writeKey(7, in: Self.fields); try emitter.encode(when) }
        if let blob { try emitter.writeKey(8, in: Self.fields); try emitter.encode(blob) }
        if let amount { try emitter.writeKey(9, in: Self.fields); try emitter.encode(amount) }
        if let legacy { try emitter.writeKey(10, in: Self.fields); try emitter.encode(legacy) }
        try emitter.endObject()
    }
    enum CodingKeys: String, CodingKey {
        case name, score, count, tags, extra, raw, exact, when, blob, amount
        case legacy = "legacy\n\"q\""
    }
}
/// Only Codable: written through the Codable bridge.
private struct EMLegacy: Codable, Equatable {
    var value: Double
    var note: String?
}
private struct EMDocument: Codable, Equatable, JSONEncodable {
    var title: String
    var items: [EMItem]
    var matrix: [[Float]]
    var flags: [Bool?]

    static let fields = JSONFieldTable(["title", "items", "matrix", "flags"])
    func encode(to emitter: inout JSONEmitter) throws {
        try emitter.beginObject()
        try emitter.writeKey(0, in: Self.fields); try emitter.encode(title)
        try emitter.writeKey(1, in: Self.fields); try emitter.encode(items)
        try emitter.writeKey(2, in: Self.fields); try emitter.encode(matrix)
        try emitter.writeKey(3, in: Self.fields); try emitter.encode(flags)
        try emitter.endObject()
    }
}

private func describe(_ error: any Error) -> String {
    switch error {
    case let failure as JSONFailure: return "failure \(failure)"
    case EncodingError.invalidValue(_, let context):
        return "invalidValue @\(context.codingPath.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: "/")) \(context.debugDescription)"
    default: return "other \(error)"
    }
}
/// The Codable path, chosen by an Encodable-only generic context.
private func codable<T: Encodable>(_ value: T, _ writer: JSONWriter, _ coding: JSONCodingOptions = .init()) -> String {
    do { return "ok " + String(decoding: try writer.encode(value, coding: coding), as: UTF8.self) } catch { return describe(error) }
}
private func direct<T: Encodable & JSONEncodable>(_ value: T, _ writer: JSONWriter, _ coding: JSONCodingOptions = .init()) -> String {
    do { return "ok " + String(decoding: try writer.encode(value, coding: coding), as: UTF8.self) } catch { return describe(error) }
}

private struct EMRandom {
    var state: UInt64
    mutating func next(_ bound: Int) -> Int {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Int((state >> 33) % UInt64(bound))
    }
    mutating func string() -> String {
        let pieces = ["a", "Zz", "é", "\u{1F600}", "\"", "\\", "\n", "\u{01}", "\u{1F}", " ", "key", "/", "\u{7F}", "ü"]
        return (0..<next(5)).map { _ in pieces[next(pieces.count)] }.joined()
    }
    mutating func double() -> Double {
        let values: [Double] = [0, -0.0, 1, -1.5, 0.1, 1e-7, 123456789.125, 1e21, 1e22, 5e-324, .greatestFiniteMagnitude, 3.141592653589793]
        return values[next(values.count)]
    }
    mutating func item(nonfinite: Bool) -> EMItem {
        EMItem(name: string(), score: nonfinite && next(4) == 0 ? .nan : double(),
               count: next(2) == 0 ? nil : next(2000) - 1000,
               tags: (0..<next(3)).map { _ in string() },
               extra: next(2) == 0 ? nil : Dictionary(uniqueKeysWithValues: (0..<next(4)).map { ("k\($0)\(string())", $0) }),
               raw: next(3) == 0 ? nil : ["b": [1, "x", nil, ["c": true]], "a": .number(try! JSONNumber(parsing: "1.50"))],
               exact: next(3) == 0 ? nil : try! JSONNumber(parsing: ["1.50", "-0", "1e2", "12345678901234567890123"][next(4)]),
               when: next(3) == 0 ? nil : Date(timeIntervalSince1970: [0, 1.5, -86400.25, 1_800_000_000][next(4)]),
               blob: next(3) == 0 ? nil : Data((0..<next(5)).map { UInt8($0 * 61) }),
               amount: next(3) == 0 ? nil : Decimal(string: ["12.3400", "-1000", "0.000001"][next(3)]),
               legacy: next(3) == 0 ? nil : EMLegacy(value: nonfinite && next(3) == 0 ? .infinity : double(), note: next(2) == 0 ? nil : string()))
    }
    mutating func document(nonfinite: Bool = false) -> EMDocument {
        EMDocument(title: string(), items: (0..<next(4)).map { _ in item(nonfinite: nonfinite) },
                   matrix: (0..<next(3)).map { _ in (0..<next(3)).map { _ in [Float(0.1), 1, -2.5e-8, 3.4e38][next(4)] } },
                   flags: (0..<next(3)).map { _ in [true, false, nil][next(3)] })
    }
}

@Test func directEmitterMatchesCodableBytesForEveryWritingOption() throws {
    var random = EMRandom(state: 42)
    var options: [JSONWritingOptions] = []
    for indentation in [nil, 0, 2, 4] as [Int?] {
        for order in [JSONWritingOptions.KeyOrder.insertion, .scalar] {
            for style in [JSONNumberTextStyle.normalized, .preserved] {
                var option = JSONWritingOptions(); option.indentation = indentation; option.keyOrder = order; option.numberStyle = style
                options.append(option)
            }
        }
    }
    var tabs = JSONWritingOptions(); tabs.indentation = 1; tabs.indentationUnit = .tabs; tabs.keyOrder = .scalar
    options.append(tabs)
    let strategies: [JSONCodingOptions] = [.init(), .init(dateStrategy: .iso8601, dataStrategy: .deferredToData), .init(dateStrategy: .secondsSince1970)]
    var failures = 0
    for round in 0..<300 {
        let document = random.document(nonfinite: round % 5 == 0)
        let writer = JSONWriter(options: options[round % options.count])
        let coding = strategies[round % strategies.count]
        let expected = codable(document, writer, coding)
        if !expected.hasPrefix("ok") { failures += 1 }
        #expect(direct(document, writer, coding) == expected, "round \(round)")
    }
    #expect(failures > 0)
    // Library types at the root.
    let writer = JSONWriter()
    #expect(direct([1.5, -0.0, .nan], writer) == codable([1.5, -0.0, .nan], writer))
    #expect(direct(["b": [1], "a": []], JSONWriter(options: { var o = JSONWritingOptions(); o.keyOrder = .scalar; return o }())) ==
            codable(["b": [1], "a": []], JSONWriter(options: { var o = JSONWritingOptions(); o.keyOrder = .scalar; return o }())))
    #expect(direct(Optional<Int>.none, writer) == codable(Optional<Int>.none, writer))
    #expect(direct(JSON.object(["z": 1, "y": .array([])]), writer) == codable(JSON.object(["z": 1, "y": .array([])]), writer))
}

@Test func directEmitterSucceedsWheneverCodableDoesUnderTightCeilings() throws {
    var random = EMRandom(state: 7)
    var document = random.document()
    while document.items.count < 2 { document = random.document() }
    // Codable encoding does not check `keyBytes` for model keys; neither does the emitter.
    let metrics: [JSONResourceMetric] = [.maxDepth, .nodes, .objectMembers, .arrayItems, .retainedBytes,
                                         .stringBytes, .outputBytes]
    for metric in metrics {
        var ceiling: UInt64 = 0
        var directFailed = false
        while ceiling <= 8192 {
            var limits = JSONLimits.balanced; limits[metric] = ceiling
            let writer = JSONWriter(options: .init(limits: limits))
            let expected = codable(document, writer), actual = direct(document, writer)
            if expected.hasPrefix("ok") { #expect(actual == expected, "\(metric) = \(ceiling)"); break }
            if !actual.hasPrefix("ok") {
                directFailed = true
                #expect(actual.contains("\(metric)"), "\(metric) = \(ceiling): \(actual)")
            }
            ceiling += metric == .retainedBytes || metric == .outputBytes ? 16 : 1
        }
        #expect(directFailed, "\(metric) is never enforced")
    }
}
