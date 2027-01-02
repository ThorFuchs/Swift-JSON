// SPDX-License-Identifier: Apache-2.0
import Testing
import Foundation
@testable import JSON

// `JSONWriter.encode` streams Codable containers to bytes. These tests hold it to the
// bytes and errors of the value tree `JSONValueEncoder` builds for the same calls.

private struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
private struct CallerError: Error {}

/// One scripted `encode(to:)`: a list of container calls, chosen at random.
private indirect enum Script: Encodable, Sendable {
    case string(String), int(Int), uint8(UInt8), uint64(UInt64), double(Double), float(Float), bool(Bool), null
    case strings([String]), ints([Int]), doubles([Double]), floats([Float]), bools([Bool])
    case date(Date), data(Data), decimal(Decimal), url(URL), json(JSON), number(JSONNumber), dictionary([String: Int])
    case payloads([String: JSON])
    case object([(String, Script)], reacquire: Bool)
    case array([Script], reacquire: Bool)
    /// Nested containers and super encoders, filled only after all members exist.
    case detached([(String, Script)])
    case detachedElements([Script])
    /// Throws after writing its members; the enclosing script catches it.
    case failing([(String, Script)])
    case caught([(String, Script)])
    /// `encode(to:)` that writes nothing.
    case unset
    case single(Script)
    case optional(Script?)

    func encode(to encoder: any Encoder) throws {
        switch self {
        case .string(let value): var c = encoder.singleValueContainer(); try c.encode(value)
        case .int(let value): var c = encoder.singleValueContainer(); try c.encode(value)
        case .uint8(let value): var c = encoder.singleValueContainer(); try c.encode(value)
        case .uint64(let value): var c = encoder.singleValueContainer(); try c.encode(value)
        case .double(let value): var c = encoder.singleValueContainer(); try c.encode(value)
        case .float(let value): var c = encoder.singleValueContainer(); try c.encode(value)
        case .bool(let value): var c = encoder.singleValueContainer(); try c.encode(value)
        case .null: var c = encoder.singleValueContainer(); try c.encodeNil()
        case .strings(let value): try value.encode(to: encoder)
        case .ints(let value): try value.encode(to: encoder)
        case .doubles(let value): try value.encode(to: encoder)
        case .floats(let value): try value.encode(to: encoder)
        case .bools(let value): try value.encode(to: encoder)
        case .date(let value): var c = encoder.singleValueContainer(); try c.encode(value)
        case .data(let value): var c = encoder.singleValueContainer(); try c.encode(value)
        case .decimal(let value): var c = encoder.singleValueContainer(); try c.encode(value)
        case .url(let value): var c = encoder.singleValueContainer(); try c.encode(value)
        case .json(let value): try value.encode(to: encoder)
        case .number(let value): try value.encode(to: encoder)
        case .dictionary(let value): var c = encoder.singleValueContainer(); try c.encode(value)
        case .payloads(let value): var c = encoder.singleValueContainer(); try c.encode(value)
        case .object(let members, let reacquire):
            var c = encoder.container(keyedBy: JSONCodingKey.self)
            for (key, value) in members {
                if reacquire { c = encoder.container(keyedBy: JSONCodingKey.self) }
                try value.write(to: &c, key: JSONCodingKey(key))
            }
        case .array(let values, let reacquire):
            var c = encoder.unkeyedContainer()
            for value in values {
                if reacquire { c = encoder.unkeyedContainer() }
                try value.write(to: &c)
            }
        case .detached(let members):
            var c = encoder.container(keyedBy: JSONCodingKey.self)
            var later: [() throws -> Void] = []
            for (index, (key, value)) in members.enumerated() {
                let key = JSONCodingKey(key)
                switch index % 5 {
                case 0: let child = c.superEncoder(forKey: key); later.append { try value.encode(to: child) }
                case 1: var child = c.nestedContainer(keyedBy: JSONCodingKey.self, forKey: key); later.append { try child.encode(value, forKey: key) }
                case 2: var child = c.nestedUnkeyedContainer(forKey: key); later.append { try child.encode(value); try child.encode(value) }
                case 3: let child = c.superEncoder(); later.append { try value.encode(to: child) }
                default: try value.write(to: &c, key: key)
                }
            }
            for action in later.reversed() { try action() }
        case .detachedElements(let values):
            var c = encoder.unkeyedContainer()
            var later: [() throws -> Void] = []
            for (index, value) in values.enumerated() {
                switch index % 4 {
                case 0: let child = c.superEncoder(); later.append { try value.encode(to: child) }
                case 1: var child = c.nestedContainer(keyedBy: JSONCodingKey.self); later.append { try child.encode(value, forKey: JSONCodingKey("k")) }
                case 2: var child = c.nestedUnkeyedContainer(); later.append { try child.encode(value) }
                default: try value.write(to: &c)
                }
            }
            for action in later.reversed() { try action() }
        case .failing(let members):
            var c = encoder.container(keyedBy: JSONCodingKey.self)
            for (key, value) in members { try value.write(to: &c, key: JSONCodingKey(key)) }
            throw CallerError()
        case .caught(let members):
            var c = encoder.container(keyedBy: JSONCodingKey.self)
            for (key, value) in members {
                do { try value.write(to: &c, key: JSONCodingKey(key)) }
                catch is CallerError {}
                catch is EncodingError { try c.encode("fallback", forKey: JSONCodingKey(key)) }
            }
        case .unset: break
        case .single(let value): var c = encoder.singleValueContainer(); try c.encode(value)
        case .optional(let value): var c = encoder.singleValueContainer(); try c.encode(value)
        }
    }
    /// Uses the container's own overload where one exists.
    private func write(to c: inout KeyedEncodingContainer<JSONCodingKey>, key: JSONCodingKey) throws {
        switch self {
        case .string(let value): try c.encode(value, forKey: key)
        case .int(let value): try c.encode(value, forKey: key)
        case .uint8(let value): try c.encode(value, forKey: key)
        case .uint64(let value): try c.encode(value, forKey: key)
        case .double(let value): try c.encode(value, forKey: key)
        case .float(let value): try c.encode(value, forKey: key)
        case .bool(let value): try c.encode(value, forKey: key)
        case .null: try c.encodeNil(forKey: key)
        case .strings(let value): try c.encode(value, forKey: key)
        case .ints(let value): try c.encode(value, forKey: key)
        case .doubles(let value): try c.encode(value, forKey: key)
        case .floats(let value): try c.encode(value, forKey: key)
        case .bools(let value): try c.encode(value, forKey: key)
        case .date(let value): try c.encode(value, forKey: key)
        case .data(let value): try c.encode(value, forKey: key)
        case .decimal(let value): try c.encode(value, forKey: key)
        case .url(let value): try c.encode(value, forKey: key)
        case .json(let value): try c.encode(value, forKey: key)
        case .number(let value): try c.encode(value, forKey: key)
        case .dictionary(let value): try c.encode(value, forKey: key)
        case .payloads(let value): try c.encode(value, forKey: key)
        case .optional(let value): try c.encodeIfPresent(value, forKey: key)
        default: try c.encode(self, forKey: key)
        }
    }
    private func write(to c: inout any UnkeyedEncodingContainer) throws {
        switch self {
        case .string(let value): try c.encode(value)
        case .int(let value): try c.encode(value)
        case .uint8(let value): try c.encode(value)
        case .uint64(let value): try c.encode(value)
        case .double(let value): try c.encode(value)
        case .float(let value): try c.encode(value)
        case .bool(let value): try c.encode(value)
        case .null: try c.encodeNil()
        case .strings(let value): try c.encode(value)
        case .ints(let value): try c.encode(value)
        case .doubles(let value): try c.encode(value)
        case .date(let value): try c.encode(value)
        case .data(let value): try c.encode(value)
        case .json(let value): try c.encode(value)
        case .number(let value): try c.encode(value)
        default: try c.encode(self)
        }
    }

    static func random(_ depth: Int, _ rng: inout SplitMix, rare: Bool, repeats: Bool = true) throws -> Script {
        let texts = ["", "plain", "q\"\\/", "line\nbreak\u{0}\u{1F}", "é", "e\u{301}", "😀 longer text with ünïcode and \"quotes\"", String(repeating: "x", count: 70)]
        let doubles = [0, -0.0, 0.1, -2.5, 1e21, 1e22, 1e-7, 5e-324, 1.7976931348623157e308, 9007199254740993, 100, 123456.789]
        func text() -> String { texts.randomElement(using: &rng)! }
        func double() -> Double { doubles.randomElement(using: &rng)! }
        func members(_ limit: Int) throws -> [(String, Script)] {
            // Few distinct names, so that keys repeat; some objects pass the linear lookup.
            let count = Int.random(in: 0...limit, using: &rng) * (Int.random(in: 0..<8, using: &rng) == 0 ? 12 : 1)
            return try (0..<count).map { index in
                let name = Bool.random(using: &rng) ? "someKey\(Int.random(in: 0...(count * 2), using: &rng))" : text()
                return (repeats ? name : "\(name)\(index)", try random(depth - 1, &rng, rare: rare, repeats: repeats))
            }
        }
        let leaf = depth <= 0
        switch Int.random(in: 0..<(leaf ? 24 : 40), using: &rng) {
        case 0, 1: return .string(text())
        case 2: return .int([0, 7, -1, 1000, .min, .max].randomElement(using: &rng)!)
        case 3: return .uint8(.random(in: .min ... .max, using: &rng))
        case 4: return .uint64([0, 9_999_999_999_999_999_999, 10_000_000_000_000_000_000, .max].randomElement(using: &rng)!)
        case 5, 6: return .double(rare && Int.random(in: 0..<4, using: &rng) == 0 ? .infinity : double())
        case 7: return .float([0, -0.0, 0.1, 3.4028235e38, 1e-45].randomElement(using: &rng)!)
        case 8: return .bool(.random(using: &rng))
        case 9: return .null
        case 10: return .strings((0..<Int.random(in: 0...3, using: &rng)).map { _ in text() })
        case 11: return .ints((0..<Int.random(in: 0...3, using: &rng)).map { $0 * 1000 - 5 })
        case 12, 13:
            return .doubles((0..<Int.random(in: 0...4, using: &rng)).map { _ in rare && Int.random(in: 0..<6, using: &rng) == 0 ? .nan : double() })
        case 14: return .floats([1.5, -0.0])
        case 15: return .bools([true, false])
        case 16: return .date(Date(timeIntervalSince1970: Double(Int.random(in: -1000...2_000_000_000, using: &rng)) + 0.25))
        case 17: return .data(Data((0..<Int.random(in: 0...20, using: &rng)).map { UInt8($0) }))
        case 18: return .decimal(Decimal(string: "12345678901234567890.0123")!)
        case 19: return .url(URL(string: "https://example.com/a?b=\"")!)
        case 20: return .json(try JSONParser().parse(#"{"b":[1.00,{"z":1e2,"a":[]}],"a":"\u00e9","n":123456789012345678901234567890}"#))
        case 21: return .number(try JSONNumber(parsing: "1.50e3"))
        case 22: return .dictionary(["some_key": 1])
        case 23: return .payloads(["otherKey": .array([.null, .string(text())])])
        case 24...28: return .object(try members(6), reacquire: .random(using: &rng))
        case 29...31: return .array(try members(5).map(\.1), reacquire: .random(using: &rng))
        case 32, 33: return .detached(try members(6))
        case 34: return .detachedElements(try members(6).map(\.1))
        case 35: return .caught(try members(5))
        case 36: return rare ? .failing(try members(3)) : .null
        case 37: return rare ? .unset : .null
        case 38: return .single(try random(depth - 1, &rng, rare: rare, repeats: repeats))
        default: return .optional(Bool.random(using: &rng) ? nil : try random(depth - 1, &rng, rare: rare, repeats: repeats))
        }
    }
}

private func describe(_ error: any Error) -> String {
    switch error {
    case EncodingError.invalidValue(let value, let context):
        let path = context.codingPath.map { key in
            "\(String(reflecting: key.stringValue)): \(String(reflecting: key.intValue))"
        }
        let underlying = context.underlyingError.map { describe($0) } ?? "nil"
        return "invalidValue \(String(reflecting: type(of: value))) @\(path) \(context.debugDescription) underlying=\(underlying)"
    default: return "\(String(reflecting: type(of: error))): \(error)"
    }
}
private func outcome(_ body: () throws -> [UInt8]) -> Result<[UInt8], DescribedError> {
    do { return .success(try body()) }
    catch {
        return .failure(.init(text: describe(error), jsonFailure: error as? JSONFailure))
    }
}
/// The first differing bytes with some context: whole documents are too long to read.
private func difference(_ a: Result<[UInt8], DescribedError>, _ b: Result<[UInt8], DescribedError>) -> String {
    guard case .success(let a) = a, case .success(let b) = b else { return "\(a) instead of \(b)".prefix(400) + "" }
    let common = zip(a, b).prefix { $0 == $1 }.count
    func window(_ bytes: [UInt8]) -> String { String(decoding: bytes.dropFirst(max(0, common - 40)).prefix(80), as: UTF8.self) }
    return "\(window(a)) instead of \(window(b))"
}
private struct DescribedError: Error, Equatable {
    let text: String
    let jsonFailure: JSONFailure?
    static func == (lhs: Self, rhs: Self) -> Bool {
        if lhs.jsonFailure != nil || rhs.jsonFailure != nil { return lhs.jsonFailure == rhs.jsonFailure }
        return lhs.text == rhs.text
    }
}

private func tree<T: Encodable>(_ value: T, _ options: JSONWritingOptions, _ coding: JSONCodingOptions) throws -> [UInt8] {
    let state = JSONCodingState(options: coding, meter: try JSONWorkMeter(limits: options.limits.intersection(coding.limits), domain: .coding))
    let box = try JSONValueEncoder.encodeBox(value, state: state)
    let bytes = try JSONWriter(options: options).write(encoded: box, meter: &state.meter)
    try state.meter.work(UInt64(bytes.count)); try state.meter.retain(UInt64(bytes.count))
    return bytes
}
private func stream<T: Encodable>(_ value: T, _ options: JSONWritingOptions, _ coding: JSONCodingOptions) throws -> [UInt8] {
    var bytes: [UInt8] = []
    try JSONWriter(options: options).encode(value, into: &bytes, coding: coding)
    return bytes
}
private let writings: [JSONWritingOptions] = [
    .init(), .init(keyOrder: .scalar), .init(indentation: 2), .init(indentation: 0, keyOrder: .scalar),
    .init(indentation: 1, keyOrder: .scalar, indentationUnit: .tabs), .init(numberStyle: .normalized),
]
private let codings: [JSONCodingOptions] = [
    .init(), .init(dateStrategy: .iso8601, keyStrategy: .snakeCase),
    .init(dateStrategy: .custom(encode: { _ in .array([.null, .object(["d": 1])]) }, decode: { _ in Date() }), dataStrategy: .deferredToData,
          nonFiniteFloats: .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")),
]

@Suite struct CodableStreamDifferentialTests {
    @Test(arguments: 0..<8) func randomScriptsMatchTheTree(seed: UInt64) throws {
        var rng = SplitMix(state: seed)
        for round in 0..<150 {
            let script = try Script.random(4, &rng, rare: round % 2 == 1)
            for options in writings {
                let coding = codings[round % codings.count]
                let streamed = outcome { try stream(script, options, coding) }, reference = outcome { try tree(script, options, coding) }
                if streamed != reference { Issue.record("\(difference(streamed, reference))") }
            }
        }
    }
    @Test(arguments: [JSONResourceMetric.maxDepth, .nodes, .objectMembers, .arrayItems, .stringBytes, .keyBytes, .aggregateTextBytes,
                      .outputBytes, .numberDigits, .absoluteExponent, .numberTokenBytes, .numericWorkUnits])
    func everyCeilingFailsWhereTheTreeFails(metric: JSONResourceMetric) throws {
        var rng = SplitMix(state: 99)
        for _ in 0..<12 {
            let script = try Script.random(3, &rng, rare: false)
            for limit: UInt64 in [0, 1, 2, 3, 5, 8, 13, 17, 21, 34, 55, 89, 324, 400] {
                var limits = JSONLimits.balanced
                limits[metric] = limit
                guard (try? limits.validate()) != nil else { continue }
                let options = JSONWritingOptions(limits: limits)
                let streamed = outcome { try stream(script, options, .init()) }, reference = outcome { try tree(script, options, .init()) }
                switch (streamed, reference) {
                case (.success(let a), .success(let b)): if a != b { Issue.record("\(difference(streamed, reference))") }
                case (.failure(let a), .failure(let b)):
                    if a != b { Issue.record("\(metric) \(limit): \(streamed) instead of \(reference)") }
                default: Issue.record("\(metric) \(limit): \(streamed) instead of \(reference)")
                }
            }
        }
    }
    /// Algorithmic work/retention can differ from the tree (e.g. moving an
    /// overwritten head member). Measure the one-ledger requirement of each
    /// script, including repeated keys, then replay at the inclusive boundary.
    @Test func measuredBudgetIncludesRepeatedKeys() throws {
        var rng = SplitMix(state: 7)
        for round in 0..<150 {
            let script = try Script.random(4, &rng, rare: false, repeats: round % 2 == 0)
            let options = writings[round % writings.count], seed = UInt64(round)
            func measured(_ limits: JSONLimits) throws -> ([UInt8], JSONOperationStatistics) {
                let state = JSONCodingState(options: .init(limits: limits),
                    meter: try JSONWorkMeter(limits: options.limits.intersection(limits), domain: .coding))
                let bytes = try JSONStreamWriter.encode(script, options: options, state: state, seed: seed)
                try state.meter.work(UInt64(bytes.count)); try state.meter.retain(UInt64(bytes.count))
                try state.check()
                return (bytes, state.meter.statistics())
            }
            let (bytes, used) = try measured(.balanced)
            #expect(bytes == (try tree(script, options, .init())))
            var limits = JSONLimits.balanced
            limits[.workUnits] = used[.workUnits]
            limits[.numericWorkUnits] = used[.numericWorkUnits]
            limits[.retainedBytes] = used.peakLogicalRetainedBytes
            #expect(try measured(limits).0 == bytes)
            limits[.workUnits] -= 1
            do {
                _ = try measured(limits)
                Issue.record("work boundary accepted at round \(round)")
            } catch let failure as JSONFailure {
                #expect(failure.resource?.metric == .workUnits)
                #expect(failure.resource?.limit == limits[.workUnits])
                #expect(failure.resource?.attemptedUsage == used[.workUnits])
            }
        }
    }
    @Test(arguments: [0, 1, 2, 5, 6, 28, 29, 30])
    func acquiredNativeKeyedContainersShareTheSameMutableBox(filler: Int) throws {
        struct Item: Encodable {
            let filler: Int
            func encode(to encoder: any Encoder) throws {
                var first = encoder.container(keyedBy: JSONCodingKey.self)
                var child = first.nestedContainer(keyedBy: JSONCodingKey.self, forKey: JSONCodingKey("child"))
                var second = encoder.container(keyedBy: JSONCodingKey.self)
                try second.encode(1, forKey: JSONCodingKey("number"))
                try child.encode(["before"], forKey: JSONCodingKey("tags"))
                for i in 0..<filler { try second.encode(i, forKey: JSONCodingKey("field\(i)")) }
                try first.encode(2, forKey: JSONCodingKey("number"))
                try child.encode(["after"], forKey: JSONCodingKey("tags"))
                try second.encode(true, forKey: JSONCodingKey("done"))
            }
        }
        let items = [Item(filler: filler), Item(filler: filler)]
        var expectedMembers: [JSONMember] = [
            JSONMember(JSONKey("child"), value: ["tags": ["after"]]),
            JSONMember(JSONKey("number"), value: 2),
        ]
        for i in 0..<filler {
            expectedMembers.append(JSONMember(JSONKey("field\(i)"), value: .number(JSONNumber(integer: i))))
        }
        expectedMembers.append(JSONMember(JSONKey("done"), value: true))
        let item = JSON.object(try JSONObject(members: expectedMembers))
        let expected = JSON.array([item, item])
        #expect(try JSONValueEncoder().encode(items) == expected)
        for options in writings {
            let reference = Array(try JSONWriter(options: options).write(expected))
            #expect(try tree(items, options, .init()) == reference)
            #expect(try stream(items, options, .init()) == reference)
        }
    }

    /// Compare the new physical layout against the previous array-only ledger.
    /// Include the inline/spill and exact-index promotion boundaries, distinct
    /// Unicode scalar keys and existing-key replacements in both directions.
    @Test(arguments: [0, 1, 4, 5, 8, 9, 31, 32, 64])
    func inlineNativeMembersPreserveArrayLedger(size: Int) throws {
        let names = Array((["é", "e\u{301}"] + (0..<size).map { "field\($0)" }).prefix(size))
        let sequence = names + Array(names.reversed())
        func run(inline: Bool, limits: JSONLimits) throws -> ([JSONKey], [String], JSONOperationStatistics) {
            var meter = try JSONWorkMeter(limits: limits, domain: .coding)
            let box = JSONEncodingBox()
            box.storage = .keyed
            var flat: [(JSONKey, JSONEncodingSlot)] = []
            var index = JSONExactKeyIndex()
            var logicalCapacity = 0
            for (position, name) in sequence.enumerated() {
                let key = JSONKey(name), slot = JSONEncodingSlot.value(.string(String(position)))
                if inline {
                    try box.setKeyedMember(key, slot: slot, meter: &meter)
                } else {
                    if let previous = try index.findBorrowingLinear(key, keyAt: { flat[$0].0 }, meter: &meter) {
                        try meter.work()
                        flat[previous] = (key, slot)
                        continue
                    }
                    try meter.require(.objectMembers, UInt64(flat.count) + 1)
                    if flat.count == logicalCapacity {
                        let next = min(Int(meter.limits[.objectMembers]), max(1, logicalCapacity * 2))
                        let bytes = UInt64(next) * JSONLogicalWeights.member
                        try meter.retain(bytes)
                        do { try meter.work(UInt64(flat.count) + 1) }
                        catch { try meter.release(bytes); throw error }
                        try meter.release(UInt64(logicalCapacity) * JSONLogicalWeights.member)
                        logicalCapacity = next
                    }
                    try index.insertAbsentBorrowingLinear(key, position: flat.count, keyAt: { flat[$0].0 }, meter: &meter)
                    flat.append((key, slot))
                }
            }
            if inline && size <= 4 { #expect(box.members.capacity == 4) }
            let members = inline ? Array(box.members) : flat
            let values = try members.map { member -> String in
                guard case .value(.string(let value)) = member.1 else {
                    throw JSONFailure(.configuration, code: .invalidOperation)
                }
                return value
            }
            return (members.map { $0.0 }, values, meter.statistics())
        }
        let (oldKeys, oldValues, oldStats) = try run(inline: false, limits: .offline)
        let (newKeys, newValues, newStats) = try run(inline: true, limits: .offline)
        #expect(newKeys == names.map { JSONKey($0) })
        #expect(newKeys == oldKeys)
        #expect(newValues == oldValues)
        #expect(newStats[.workUnits] == oldStats[.workUnits])
        #expect(newStats[.retainedBytes] == oldStats[.retainedBytes])
        #expect(newStats.peakLogicalRetainedBytes == oldStats.peakLogicalRetainedBytes)
        for (metric, ceiling) in [(JSONResourceMetric.workUnits, oldStats[.workUnits]),
                                  (.retainedBytes, oldStats.peakLogicalRetainedBytes)] where ceiling > 0 {
            var limits = JSONLimits.offline
            limits[metric] = ceiling
            #expect(try run(inline: true, limits: limits).1 == oldValues)
            limits[metric] -= 1
            let before = outcome { _ = try run(inline: false, limits: limits); return [] }
            let after = outcome { _ = try run(inline: true, limits: limits); return [] }
            #expect(before == after)
            if case .success = after { Issue.record("inline members accepted one below their \(metric) boundary") }
        }
        let entries: [(String, Script)] = sequence.enumerated().map { ($0.element, .int($0.offset)) }
        let script = Script.array([.object(entries, reacquire: true)], reacquire: true)
        for options in writings {
            #expect(try stream(script, options, .init()) == tree(script, options, .init()))
        }
    }

    @Test func retainedScalarArraysKeepTheirValueAndOutput() throws {
        struct Item: Encodable {
            let text: [String]
            let flags: [Bool]
        }
        let items = [
            Item(text: ["a", "é", "e\u{301}", "\n\"\\", "🦊"], flags: [true, false, true]),
            Item(text: [], flags: []),
            Item(text: ["last"], flags: [false]),
        ]
        let expected = JSON.array(items.map { item in
            .object(["text": .array(item.text.map { .string($0) }),
                     "flags": .array(item.flags.map { .boolean($0) })])
        })
        #expect(try JSONValueEncoder().encode(items) == expected)
        for options in writings {
            let reference = Array(try JSONWriter(options: options).write(expected))
            #expect(try tree(items, options, .init()) == reference)
            #expect(try stream(items, options, .init()) == reference)
        }
        let script = Script.array([
            .object([("tags", .strings(["first"])), ("flags", .bools([false])),
                     ("tags", .strings(["replacement", "é"])), ("flags", .bools([true, true]))], reacquire: true),
            .array([.strings(["x", "y"]), .strings([])], reacquire: true),
        ], reacquire: true)
        for options in writings {
            #expect(try stream(script, options, .init()) == tree(script, options, .init()))
        }
    }

    @Test func retainedScalarArrayAdmissionKeepsTheOriginalLedger() throws {
        let arrays: [JSONEncodingScalarArray] = [
            .strings(["a", "é", "e\u{301}", String(repeating: "x", count: 1024)]),
            .booleans([true, false, true]),
            .strings([]), .booleans([]),
        ]
        for array in arrays {
            let reference = JSON.array((0..<array.count).map { array[$0] })
            func run(borrowed: Bool, limits: JSONLimits) throws -> JSONOperationStatistics {
                var meter = try JSONWorkMeter(limits: limits, domain: .coding)
                if borrowed {
                    try JSONAdmission.scalarArray(count: array.count, element: { array[$0] }, meter: &meter, owned: true)
                } else {
                    try JSONAdmission.value(reference, meter: &meter, owned: true)
                }
                return meter.statistics()
            }
            let old = try run(borrowed: false, limits: .offline)
            let new = try run(borrowed: true, limits: .offline)
            for metric in [JSONResourceMetric.workUnits, .nodes, .aggregateTextBytes, .retainedBytes] {
                #expect(old[metric] == new[metric])
            }
            #expect(old.peakLogicalRetainedBytes == new.peakLogicalRetainedBytes)
            for (metric, ceiling) in [(JSONResourceMetric.workUnits, old[.workUnits]),
                                      (.retainedBytes, old.peakLogicalRetainedBytes)] {
                var limits = JSONLimits.offline
                limits[metric] = ceiling
                _ = try run(borrowed: true, limits: limits)
                limits[metric] -= 1
                let before = outcome { _ = try run(borrowed: false, limits: limits); return [] }
                let after = outcome { _ = try run(borrowed: true, limits: limits); return [] }
                #expect(before == after)
                if case .success = after { Issue.record("scalar array accepted one below its \(metric) boundary") }
            }
        }
    }

    /// A native child can borrow its existing members for the linear index.
    /// Force fingerprint collisions, exact Unicode comparisons, repeated keys and
    /// promotion to the hashed table to compare the complete accounting contract.
    @Test func borrowedLinearIndexPreservesExactProbesAndBudgets() throws {
        let names = ["é", "e\u{301}"] + (0..<80).map { "field\($0)" }
        let sequence = Array(names.prefix(20)) + Array(names.prefix(8).reversed()) + Array(names.dropFirst(20)) + Array(names.reversed())
        func run(borrowed: Bool, limits: JSONLimits) throws -> ([Int], JSONOperationStatistics) {
            var meter = try JSONWorkMeter(limits: limits, domain: .coding)
            var index = JSONExactKeyIndex(fingerprintMask: 0)
            var keys: [JSONKey] = [], positions: [Int] = []
            for name in sequence {
                let key = JSONKey(name)
                let found: Int?
                if borrowed {
                    found = try index.findBorrowingLinear(key, keyAt: { keys[$0] }, meter: &meter)
                } else {
                    found = try index.find(key, meter: &meter)
                }
                if let found { positions.append(found); continue }
                if borrowed {
                    try index.insertAbsentBorrowingLinear(key, position: keys.count, keyAt: { keys[$0] }, meter: &meter)
                } else {
                    try index.insertAbsent(key, position: keys.count, meter: &meter)
                }
                positions.append(keys.count); keys.append(key)
            }
            return (positions, meter.statistics())
        }
        let (reference, used) = try run(borrowed: false, limits: .offline)
        let (actual, borrowedUsed) = try run(borrowed: true, limits: .offline)
        #expect(reference == actual)
        #expect(actual[0] == 0 && actual[1] == 1)
        #expect(used[.workUnits] == borrowedUsed[.workUnits])
        #expect(used.peakLogicalRetainedBytes == borrowedUsed.peakLogicalRetainedBytes)
        #expect(used[.retainedBytes] == borrowedUsed[.retainedBytes])
        for (metric, ceiling) in [(JSONResourceMetric.workUnits, used[.workUnits]),
                                  (.retainedBytes, used.peakLogicalRetainedBytes)] {
            var limits = JSONLimits.offline
            limits[metric] = ceiling
            #expect(try run(borrowed: true, limits: limits).0 == reference)
            limits[metric] -= 1
            let old = outcome { _ = try run(borrowed: false, limits: limits); return [] }
            let new = outcome { _ = try run(borrowed: true, limits: limits); return [] }
            #expect(old == new)
            if case .success = new { Issue.record("index accepted one below its \(metric) boundary") }
        }
    }

    @Test func largeObjectsReplaceEarlierMembersInPlace() throws {
        let names = (0..<400).map { "name\($0 % 300)" }
        let script = Script.object(names.enumerated().map { ($1, $0 % 7 == 0 ? .array([.int($0)], reacquire: false) : .int($0)) }, reacquire: false)
        for options in writings {
            #expect(outcome { try stream(script, options, .init()) } == outcome { try tree(script, options, .init()) })
        }
        let decoded = try JSONParser().parse(stream(script, .init(), .init()))
        guard case .object(let object) = decoded else { Issue.record("not an object"); return }
        #expect(object.count == 300)
    }
    @Test func encoderKeptPastItsCallMatchesTheTree() throws {
        final class Keeper { var container: KeyedEncodingContainer<JSONCodingKey>?; var encoder: (any Encoder)? }
        struct Keeping: Encodable {
            let keeper: Keeper
            func encode(to encoder: any Encoder) throws {
                keeper.container = encoder.container(keyedBy: JSONCodingKey.self); keeper.encoder = encoder
                try keeper.container?.encode(1, forKey: JSONCodingKey("a"))
            }
        }
        struct Outer: Encodable {
            let keeper: Keeper, swallows: Bool, usesParent: Bool
            struct UsesParent: Encodable {
                let keeper: Keeper
                func encode(to encoder: any Encoder) throws {
                    var child = encoder.singleValueContainer()
                    try child.encode(1)
                    try keeper.container?.encode(3, forKey: JSONCodingKey("late"))
                }
            }
            func encode(to encoder: any Encoder) throws {
                var c = encoder.container(keyedBy: JSONCodingKey.self)
                if usesParent {
                    keeper.container = c
                    do { try c.encode(UsesParent(keeper: keeper), forKey: JSONCodingKey("child")) } catch { if !swallows { throw error } }
                    return
                }
                try c.encode(Keeping(keeper: keeper), forKey: JSONCodingKey("first"))
                do { try keeper.container?.encode(2, forKey: JSONCodingKey("late")) } catch { if !swallows { throw error } }
                try c.encode(Keeping(keeper: Keeper()), forKey: JSONCodingKey("second"))
            }
        }
        for swallows in [false, true] {
            for usesParent in [false, true] {
                let reference = try tree(Outer(keeper: Keeper(), swallows: swallows, usesParent: usesParent), .init(), .init())
                #expect(try stream(Outer(keeper: Keeper(), swallows: swallows, usesParent: usesParent), .init(), .init()) == reference)
            }
        }
    }
    @Test func traversalScratchDoesNotCarryFramesBetweenDetachedTrees() throws {
        struct Child: Encodable {
            let id: Int
            func encode(to encoder: any Encoder) throws {
                var c = encoder.container(keyedBy: JSONCodingKey.self)
                try c.encode(id, forKey: JSONCodingKey("z"))
                if id.isMultiple(of: 3) {
                    try c.encode([id, -id], forKey: JSONCodingKey("a"))
                } else {
                    var nested = c.nestedContainer(keyedBy: JSONCodingKey.self, forKey: JSONCodingKey("a"))
                    try nested.encode("value \(id)", forKey: JSONCodingKey("nested"))
                }
            }
        }
        struct Parent: Encodable {
            func encode(to encoder: any Encoder) throws {
                var c = encoder.container(keyedBy: JSONCodingKey.self)
                let late = c.superEncoder(forKey: JSONCodingKey("late"))
                var pending = late.unkeyedContainer()
                // An unset marker that is replaced must never be expanded.
                _ = c.superEncoder(forKey: JSONCodingKey("overwritten"))
                for id in 0..<100 {
                    try c.encode(Child(id: id), forKey: JSONCodingKey("child\(id)"))
                }
                try pending.encode(Child(id: 123))
                try c.encode(Child(id: -1), forKey: JSONCodingKey("overwritten"))
            }
        }
        for options in writings {
            #expect(try stream(Parent(), options, .init()) == tree(Parent(), options, .init()))
        }
    }
    @Test func nestedDoubleArraysMatchTreeAcrossWritingAndCodingStrategies() throws {
        struct Matrix: Encodable { let coordinates: [[Double]] }
        struct Repeated: Encodable {
            let rows: [[Double]]
            func encode(to encoder: any Encoder) throws {
                var c = encoder.container(keyedBy: JSONCodingKey.self)
                try c.encode([[1.0]], forKey: JSONCodingKey("matrix"))
                try c.encode("between", forKey: JSONCodingKey("other"))
                try c.encode(rows, forKey: JSONCodingKey("matrix"))
            }
        }
        let matrices: [[[Double]]] = [[], [[], []], [[0, 1.25, 5e-324], [], [1e20, -1.5]],
                                      [[-0.0], [1]], [[1, .infinity], [.nan]]]
        for rows in matrices {
            for options in writings {
                for coding in codings {
                    #expect(outcome { try stream(Matrix(coordinates: rows), options, coding) } ==
                            outcome { try tree(Matrix(coordinates: rows), options, coding) })
                    #expect(outcome { try stream([rows], options, coding) } ==
                            outcome { try tree([rows], options, coding) })
                    #expect(outcome { try stream(Repeated(rows: rows), options, coding) } ==
                            outcome { try tree(Repeated(rows: rows), options, coding) })
                }
            }
        }
    }
    @Test(arguments: [JSONResourceMetric.maxDepth, .arrayItems, .nodes])
    func nestedDoubleArraysPreserveShapeAndNodeFailures(metric: JSONResourceMetric) throws {
        struct Matrix: Encodable { let coordinates: [[Double]] }
        let value = Matrix(coordinates: [[1, 2], [], [3, 4]])
        for ceiling in UInt64(0)...12 {
            var limits = JSONLimits.balanced
            limits[metric] = ceiling
            guard (try? limits.validate()) != nil else { continue }
            let options = JSONWritingOptions(limits: limits)
            #expect(outcome { try stream(value, options, .init()) } ==
                    outcome { try tree(value, options, .init()) })
        }
    }
    @Test func nestedDoubleArraysUseBoundedWorkAndCancellation() async throws {
        struct Matrix: Encodable, Sendable {
            let rows: [[Double]]
            func encode(to encoder: any Encoder) throws {
                var c = encoder.container(keyedBy: JSONCodingKey.self)
                try c.encode(rows, forKey: JSONCodingKey("matrix"))
            }
        }
        let matrix = Matrix(rows: Array(repeating: [1.25, 2.5], count: 10_000))
        let writing = JSONWritingOptions(limits: .offline)
        let coding = JSONCodingOptions(limits: .offline)
        #expect(try stream(matrix, writing, coding) == tree(matrix, writing, coding))
        func measured(_ limits: JSONLimits) throws -> ([UInt8], JSONOperationStatistics) {
            let state = JSONCodingState(options: .init(limits: limits),
                meter: try JSONWorkMeter(limits: limits, domain: .coding))
            let bytes = try JSONStreamWriter.encode(matrix, options: writing, state: state, seed: 1)
            return (bytes, state.meter.statistics())
        }
        let (bytes, used) = try measured(.offline)
        #expect(used[.nodes] == 30_002)
        var tight = JSONLimits.offline
        tight[.workUnits] = used[.workUnits]
        #expect(try measured(tight).0 == bytes)
        tight[.workUnits] -= 1
        do {
            _ = try measured(tight)
            Issue.record("matrix did not exhaust its measured work budget")
        } catch let failure as JSONFailure {
            #expect(failure.resource?.metric == .workUnits)
            #expect(failure.resource?.limit == tight[.workUnits])
        }
        // Cancel from the meter while the optimized path owns work, rather than
        // asking a caller callback to cancel itself.
        let task = Task {
            let state = JSONCodingState(options: coding,
                meter: try JSONWorkMeter(limits: .offline, domain: .coding))
            state.meter.checkpointObserver = { work in
                if work >= 2048 { withUnsafeCurrentTask { $0?.cancel() } }
            }
            return try JSONStreamWriter.encode(matrix, options: writing, state: state)
        }
        await #expect(throws: JSONFailure.cancelled) { try await task.value }
    }
    @Test func interoperabilityProfilesStillJudgeTheDocument() throws {
        let writer = JSONWriter(options: .init(interoperability: .iJSON))
        #expect(try writer.encode(["a": 1]) == Data(#"{"a":1}"#.utf8))
        #expect(throws: JSONFailure.self) { try writer.encode(["a": UInt64.max]) }
        #expect(throws: JSONFailure.self) { try writer.encode(["\u{FFFE}"]) }
    }
    @Test func cancellationInsideACallbackEndsTheEncode() async throws {
        struct Cancelling: Encodable {
            func encode(to encoder: any Encoder) throws {
                withUnsafeCurrentTask { $0?.cancel() }
                var c = encoder.singleValueContainer(); try c.encode("x")
            }
        }
        let task = Task { try stream([Cancelling()], .init(), .init()) }
        await #expect(throws: JSONFailure.cancelled) { try await task.value }
    }
}

// Encoders point to the coding state, so one that the state keeps must be dropped when
// the document ends; otherwise every encode of a nested container leaks.
@Test func streamedEncodesReleaseTheirState() throws {
    final class Probe { weak var state: JSONCodingState?; var kept: [any Encoder] = [] }
    struct Nested: Encodable { let value = ["a": [1, 2]] }
    struct Model: Encodable {
        let probe: Probe, keeps: Bool, fails: Bool
        enum CodingKeys: CodingKey { case parent, nested, items }
        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            let parent = container.superEncoder(forKey: .parent)
            probe.state = (parent as? JSONNativeEncoder)?.state
            if keeps { probe.kept.append(parent) }
            try Nested().encode(to: parent)
            var nested = container.nestedContainer(keyedBy: CodingKeys.self, forKey: .nested)
            try nested.encode(Nested(), forKey: .items)
            var items = container.nestedUnkeyedContainer(forKey: .items)
            try items.encode(Nested()); try items.encode([Nested()])
            if fails { throw CancellationError() }
        }
    }
    for (keeps, fails) in [(false, false), (false, true), (true, false)] {
        let probe = Probe(), model = Model(probe: probe, keeps: keeps, fails: fails)
        if fails { #expect(throws: (any Error).self) { try JSONWriter().encode(model) as Data } }
        else { _ = try JSONWriter().encode(model) as Data }
        #expect((probe.state != nil) == keeps)
        probe.kept = []
    }
    // An encoder used after the document ended, then let go.
    let probe = Probe()
    _ = try JSONWriter().encode(Model(probe: probe, keeps: true, fails: false)) as Data
    do { var late = probe.kept[0].container(keyedBy: Model.CodingKeys.self); try? late.encode(Nested(), forKey: .items) }
    probe.kept = []
    #expect(probe.state == nil)
}

/// Random encodes that keep every encoder and container they see and use them at any
/// later time: while inner values encode, after they ended, and repeatedly. The stream
/// must write what the tree writes, also when the caller swallows errors.
private final class Wanderer: Encodable {
    final class Handles {
        var generator: SplitMix
        var steps: Int
        var keyed: [KeyedEncodingContainer<JSONCodingKey>] = [], unkeyed: [any UnkeyedEncodingContainer] = [], encoders: [any Encoder] = []
        var seen: [String] = []
        init(seed: UInt64) { generator = .init(state: seed); steps = 24 }
        func pick(_ count: Int) -> Int { Int(generator.next() % UInt64(count)) }
    }
    struct SplitMix {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }
    static let names = ["a", "b", "q\"\\,[", "é", "e\u{301}", "\u{1},}", "super", "long name, with: {punctuation}"]
    let handles: Handles
    init(_ handles: Handles) { self.handles = handles }

    func encode(to encoder: any Encoder) throws {
        handles.encoders.append(encoder)
        switch handles.pick(8) {
        case 0: var c = encoder.singleValueContainer(); try c.encode(handles.pick(100))
        case 1: var c = encoder.singleValueContainer(); try c.encode(self)
        case 2: break
        case 3, 4: handles.unkeyed.append(encoder.unkeyedContainer())
        default: handles.keyed.append(encoder.container(keyedBy: JSONCodingKey.self))
        }
        for _ in 0..<1 + handles.pick(5) { try step() }
    }
    private func step() throws {
        guard handles.steps > 0 else { return }
        handles.steps -= 1
        do {
            if handles.pick(3) > 0, !handles.keyed.isEmpty { try keyed() }
            else if handles.pick(4) > 0, !handles.unkeyed.isEmpty { try unkeyed() }
            else {
                let encoder = handles.encoders[handles.pick(handles.encoders.count)]
                handles.seen.append(encoder.codingPath.map(\.stringValue).joined(separator: "/"))
                var c = encoder.singleValueContainer(); try c.encode("late")
            }
        } catch {
            handles.seen.append(error is EncodingError ? "coding" : "\(error)")
            if handles.pick(4) == 0 { throw error }
        }
    }
    private func keyed() throws {
        // Usually the newest, so that deep and ordinary orders both occur.
        let index = handles.pick(2) == 0 ? handles.keyed.count - 1 : handles.pick(handles.keyed.count)
        var c = handles.keyed[index]
        let key = JSONCodingKey(Self.names[handles.pick(Self.names.count)])
        switch handles.pick(12) {
        case 0: try c.encodeNil(forKey: key)
        case 1: try c.encode(Self.names[handles.pick(Self.names.count)], forKey: key)
        case 2: try c.encode([1.5, -0.0], forKey: key)
        case 3: try c.encode(["x,", "]"], forKey: key)
        case 4: handles.keyed.append(c.nestedContainer(keyedBy: JSONCodingKey.self, forKey: key))
        case 5: handles.unkeyed.append(c.nestedUnkeyedContainer(forKey: key))
        case 6: handles.encoders.append(handles.pick(2) == 0 ? c.superEncoder() : c.superEncoder(forKey: key))
        case 7: try c.encode(Int8(handles.pick(99)), forKey: key)
        default: try c.encode(Wanderer(handles), forKey: key)
        }
    }
    private func unkeyed() throws {
        let index = handles.pick(2) == 0 ? handles.unkeyed.count - 1 : handles.pick(handles.unkeyed.count)
        var c = handles.unkeyed[index]
        handles.seen.append("\(c.count)")
        switch handles.pick(9) {
        case 0: try c.encodeNil()
        case 1: try c.encode(Self.names[handles.pick(Self.names.count)])
        case 2: try c.encode(0.25)
        case 3: handles.keyed.append(c.nestedContainer(keyedBy: JSONCodingKey.self))
        case 4: handles.unkeyed.append(c.nestedUnkeyedContainer())
        case 5: handles.encoders.append(c.superEncoder())
        default: try c.encode(Wanderer(handles))
        }
    }
}
@Test func keptEncodersAndContainersWriteLikeTheTree() throws {
    var written = 0
    for seed in 0..<UInt64(6000) {
        let options = writings[Int(seed) % writings.count]
        let a = Wanderer.Handles(seed: seed), b = Wanderer.Handles(seed: seed)
        let expected = outcome { try tree(Wanderer(a), options, .init()) }
        let actual = outcome { try stream(Wanderer(b), options, .init()) }
        #expect(actual == expected, "seed \(seed)")
        #expect(a.seen == b.seen, "seed \(seed)")
        if case .success = expected { written += 1 }
        if actual != expected || a.seen != b.seen { break }
    }
    #expect(written > 1000)
}
