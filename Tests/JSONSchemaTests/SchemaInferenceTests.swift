// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import JSON
import JSONSchema

private func json(_ text: String) throws -> JSON { try JSONParser().parse(text) }
/// The inferred schema as text, without `$schema`.
private func inferred(_ samples: [String], _ configure: (inout JSONSchemaInferenceOptions) -> Void = { _ in }) throws -> String {
    var options = JSONSchemaInferenceOptions()
    configure(&options)
    let raw = try JSONSchemaInference.infer(from: samples.map(json), options: options).raw
    #expect(raw.objectValue?["$schema"] == "https://json-schema.org/draft/2020-12/schema")
    return try JSON.object(#require(raw.objectValue).removing("$schema")).text()
}
private extension JSON { func text() throws -> String { String(decoding: try JSONWriter().write(self), as: UTF8.self) } }
private let everything: JSONSchemaInferenceOptions = {
    var options = JSONSchemaInferenceOptions(limits: .offline)
    options.closesObjects = true; options.enumLimit = 5; options.detectsFormats = true
    options.includesBounds = true; options.exampleLimit = 2; options.tupleLimit = 3
    return options
}()
private func expectValid(_ samples: [JSON], _ options: JSONSchemaInferenceOptions, _ label: String) throws {
    let schema = try JSONSchemaInference.infer(from: samples, options: options)
    let plan = try JSONSchemaCompiler(options: .init(limits: .offline)).compile(schema)
    let validator = JSONSchemaValidator(options: .init(limits: .offline, formatAssertion: true))
    for sample in samples {
        let result = try validator.validate(sample, against: plan)
        if !result.isValid {
            Issue.record("\(label): \(try sample.text().prefix(200)) against \(try schema.raw.text().prefix(400)): \(result.issues.first?.keywordLocation.string ?? "")")
        }
    }
}

@Test func inferenceDescribesRecords() throws {
    #expect(try inferred([#"{"b":1,"a":"x"}"#, #"{"a":null,"c":[1,2.5],"b":2}"#, #"{"b":3,"a":"y","d":{"e":true}}"#]) == #"""
        {"type":"object","properties":{"b":{"type":"integer"},"a":{"type":["string","null"]},"c":{"type":"array","items":{"type":"number"}},"d":{"type":"object","properties":{"e":{"type":"boolean"}},"required":["e"]}},"required":["b","a"]}
        """#)
}

@Test func inferenceKeepsIntegerOnlyForIntegerSpellings() throws {
    #expect(try inferred(["1", "-0", "123456789012345678901234567890"]) == #"{"type":"integer"}"#)
    for other in ["1.0", "1e2", "0.5"] { #expect(try inferred(["1", other]) == #"{"type":"number"}"#) }
    let double = try JSONSchemaInference.infer(from: [.number(JSONNumber.fromFiniteDouble(2))]).raw
    #expect(double.objectValue?["type"] == "number")
}

@Test func inferenceMergesArraysAndMixedKinds() throws {
    #expect(try inferred(["[]"]) == #"{"type":"array"}"#)
    #expect(try inferred(["[]", "[[1],[],[null]]"]) == #"{"type":"array","items":{"type":"array","items":{"type":["integer","null"]}}}"#)
    // The order of `type` does not depend on the order of the data.
    #expect(try inferred(["null", "true", "1", #""x""#, "[]", "{}"]) == #"{"type":["object","array","string","integer","boolean","null"]}"#)
    // Required is counted per object, wherever the object occurs.
    #expect(try inferred([#"[{"a":1},7,{"a":2,"b":3}]"#]) == #"{"type":"array","items":{"type":["object","integer"],"properties":{"a":{"type":"integer"},"b":{"type":"integer"}},"required":["a"]}}"#)
}

@Test func inferenceWithoutSamplesAcceptsEverything() throws {
    #expect(try inferred([]) == "{}")
}

@Test func inferenceKeepsKeysApartByScalars() throws {
    let raw = try JSONSchemaInference.infer(from: [json(#"{"\u00e9":1}"#), json(#"{"e\u0301":1}"#)]).raw
    #expect(raw.objectValue?["properties"]?.objectValue?.count == 2 && raw.objectValue?["required"] == nil)
}

@Test func inferenceClosesObjectsOnRequest() throws {
    #expect(try inferred([#"{"a":{}}"#]) { $0.closesObjects = true }
        == #"{"type":"object","properties":{"a":{"type":"object","additionalProperties":false}},"required":["a"],"additionalProperties":false}"#)
    #expect(try inferred(["1"]) { $0.closesObjects = true } == #"{"type":"integer"}"#)
}

@Test func inferenceListsRepeatedStringsAsEnum() throws {
    let colors = [#""red""#, #""blue""#, #""red""#, "null", #""blue""#]
    #expect(try inferred(colors) == #"{"type":["string","null"]}"#)
    #expect(try inferred(colors) { $0.enumLimit = 2 } == #"{"type":["string","null"],"enum":["red","blue",null]}"#)
    #expect(try inferred(colors) { $0.enumLimit = 1 } == #"{"type":["string","null"]}"#)
    let dates = [#""2026-12-25""#, #""2026-12-25""#]
    #expect(try inferred(dates) { $0.enumLimit = 2; $0.detectsFormats = true } == #"{"type":"string","format":"date"}"#)
    // Names that do not repeat, and strings mixed with other kinds, are no enumeration.
    #expect(try inferred([#""a""#, #""b""#, #""a""#]) { $0.enumLimit = 9 } == #"{"type":"string"}"#)
    #expect(try inferred([#""a""#, #""a""#, "1"]) { $0.enumLimit = 9 } == #"{"type":["string","integer"]}"#)
}

@Test func inferenceDetectsFormatsThatEveryStringHas() throws {
    func format(_ samples: String...) throws -> JSON? {
        var options = JSONSchemaInferenceOptions(); options.detectsFormats = true
        return try JSONSchemaInference.infer(from: samples.map { .string($0) }, options: options).raw.objectValue?["format"]
    }
    #expect(try format("2026-12-25T20:50:01Z", "2026-12-25T20:50:01.5+01:00") == "date-time")
    #expect(try format("2026-12-25") == "date")
    #expect(try format("2026-02-30") == nil)
    #expect(try format("123e4567-e89b-12d3-a456-426614174000") == "uuid")
    #expect(try format("https://example.com/a?b=c") == "uri")
    #expect(try format("a@example.com") == "email")
    #expect(try format("note:x") == nil)
    #expect(try format("2026-12-25", "") == nil)
    #expect(try format("2026-12-25", "2026-12-25T20:50:01Z") == nil)
    #expect(try inferred([#""2026-12-25""#]) == #"{"type":"string"}"#)
}

@Test func inferenceBoundsAndExamplesKeepExactNumbers() throws {
    let samples = ["2.50", "9007199254740993", "-1", "2.5", #""x""#]
    #expect(try inferred(samples) { $0.includesBounds = true } == #"{"type":["string","number"],"minimum":-1,"maximum":9007199254740993}"#)
    #expect(try inferred(samples) { $0.exampleLimit = 9 } == #"{"type":["string","number"],"examples":[2.5,9007199254740993,-1,"x"]}"#)
    #expect(try inferred(samples) { $0.exampleLimit = 1 } == #"{"type":["string","number"],"examples":[2.5]}"#)
}

@Test func inferenceDescribesFixedLengthsByPositionOnRequest() throws {
    let pairs = [#"[1,"a"]"#, "[2.5,null]"]
    #expect(try inferred(pairs) == #"{"type":"array","items":{"type":["string","number","null"]}}"#)
    let tuple = #"{"type":"array","prefixItems":[{"type":"number"},{"type":["string","null"]}],"items":false,"minItems":2}"#
    #expect(try inferred(pairs) { $0.tupleLimit = 2 } == tuple)
    // Any other length, before or after, and lengths over the limit, give one shared schema.
    let shared = #"{"type":"array","items":{"type":["string","number","null"]}}"#
    for samples in [pairs + ["[]"], ["[]"] + pairs, pairs + ["[1,1,1]"], ["[1]"] + pairs] {
        #expect(try inferred(samples) { $0.tupleLimit = 3 } == shared)
    }
    #expect(try inferred(pairs) { $0.tupleLimit = 1 } == shared)
}

@Test func inferenceLosesNothingWhenPositionsAreMerged() throws {
    // Nested arrays and objects seen by position first, then as one shared schema.
    let samples = [#"[{"a":[1,2],"b":"2026-12-25"},{"a":[1,2,3],"c":[]}]"#, #"[{"a":["x",null],"b":"z"}]"#, #"[[["k"],[1,1]],[[{"d":1}]]]"#]
    let merged = try inferred(samples) { $0 = everything; $0.enumLimit = 0; $0.exampleLimit = 0 }
    var swapped = everything; swapped.tupleLimit = 0; swapped.enumLimit = 0; swapped.exampleLimit = 0
    let direct = try JSON.object(#require(JSONSchemaInference.infer(from: samples.map(json), options: swapped).raw.objectValue).removing("$schema"))
    #expect(try json(merged) == direct)
}

/// Deterministic pseudorandom values from a small vocabulary, so places repeat.
private struct Generator {
    var state: UInt64
    mutating func next(_ bound: Int) -> Int {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Int((state >> 33) % UInt64(bound))
    }
    mutating func value(depth: Int) -> JSON {
        switch next(depth > 0 ? 10 : 7) {
        case 0: return .null
        case 1: return .boolean(next(2) == 0)
        case 2: return .number(JSONNumber(integer: next(2000) - 1000))
        case 3: return .number(try! JSONParser().parse(["2.50", "1e3", "-0.0", "1.0", "9007199254740993"][next(5)]).numberValue!)
        case 4...6: return .string(["", "red", "blue", "2026-12-25", "2026-12-25T20:50:01Z", "a@b.example", "https://x.example/", "é"][next(8)])
        case 7: return .array((0..<next(4)).map { _ in value(depth: depth - 1) })
        default:
            var members: [JSONMember] = []
            for key in ["a", "b", "c", "e\u{301}", "é"] where next(3) > 0 { members.append(JSONMember(JSONKey(key), value: value(depth: depth - 1))) }
            return .object(try! JSONObject(members: members))
        }
    }
}

/// Replaces every array by a list holding it and an empty one, so that no place in the
/// result keeps one length.
private func endingPositions(_ value: JSON) -> JSON {
    switch value {
    case .array(let elements): .array([.array(elements.map(endingPositions)), .array([]), .array([]), .array([])])
    case .object(let object): .object(try! JSONObject(members: object.map { JSONMember($0.key, value: endingPositions($0.value)) }))
    default: value
    }
}

@Test func generatedSamplesValidateAgainstTheirInferredSchema() throws {
    for seed in 0..<300 {
        var generator = Generator(state: UInt64(seed) &* 0x9E3779B97F4A7C15)
        let samples = (0..<(1 + seed % 7)).map { _ in generator.value(depth: 5) }
        // Lengths 0 and 1 end every description by position; what was merged must equal
        // what is observed in one shared schema from the start.
        let mixed: [JSON] = [.array(samples), .array([.array(samples)]), .array([])]
        var tuples = everything, plain = everything
        tuples.enumLimit = 0; tuples.exampleLimit = 0; plain.enumLimit = 0; plain.exampleLimit = 0; plain.tupleLimit = 0
        let ended = samples.map(endingPositions)
        #expect(try JSONSchemaInference.infer(from: ended, options: tuples).raw == JSONSchemaInference.infer(from: ended, options: plain).raw, "seed \(seed)")
        // Compiling takes most of the time, so only some seeds are validated.
        guard seed % 15 == 0 else { continue }
        try expectValid(samples, .init(), "seed \(seed)")
        try expectValid(samples, everything, "seed \(seed), all options")
        try expectValid(mixed, tuples, "seed \(seed), merged")
    }
}

private let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/External")

@Test func conformanceSuiteDocumentsValidateAgainstTheirInferredSchema() throws {
    let syntax = try FileManager.default.contentsOfDirectory(at: fixtures.appendingPathComponent("syntax/test_parsing"), includingPropertiesForKeys: nil)
    let schema = try FileManager.default.contentsOfDirectory(at: fixtures.appendingPathComponent("schema/tests/draft2020-12"), includingPropertiesForKeys: nil)
    var accepted: [JSON] = []
    // Documents named n_ must not parse. One of them is empty, and reading an empty file leaks in Foundation on Linux.
    for file in (syntax + schema).sorted(by: { $0.path < $1.path }) where file.pathExtension == "json" && !file.lastPathComponent.hasPrefix("n_") {
        guard let value = try? JSONParser().parse(Data(contentsOf: file)) else { continue }
        accepted.append(value)
    }
    #expect(accepted.count > 130)
    try expectValid(accepted, .init(limits: .offline), "default options")
    try expectValid(accepted, everything, "all options")
}

@Test func inferenceIsBoundedAndReportsItsWork() throws {
    let records = try (0..<200).map { try json(#"{"id":\#($0),"name":"n\#($0)"}"#) }
    var statistics = try JSONOperationReport.collecting { statistics in try JSONSchemaInference.infer(from: records, statistics: &statistics) }.statistics
    let work = statistics[.workUnits], retained = statistics[.retainedBytes]
    #expect(work > 0)
    // Memory follows the schema, not the number of records.
    _ = try JSONSchemaInference.infer(from: records + records, statistics: &statistics)
    #expect(statistics[.workUnits] > work && statistics[.retainedBytes] == retained)

    var small = JSONSchemaInferenceOptions(); small.limits[.workUnits] = work - 1
    #expect(throws: JSONFailure.self) { try JSONSchemaInference.infer(from: records, options: small) }
    var narrow = JSONSchemaInferenceOptions(); narrow.limits[.objectMembers] = 3
    // Each record is small enough, but the schema would need more properties than allowed.
    #expect(throws: JSONFailure.self) { try JSONSchemaInference.infer(from: (0..<4).map { try json(#"{"k\#($0)":1}"#) }, options: narrow) }
    var negative = JSONSchemaInferenceOptions(); negative.enumLimit = -1
    #expect(throws: JSONFailure(.configuration, code: .invalidLimits)) { try JSONSchemaInference.infer(from: [], options: negative) }
}

@Test func inferenceDoesNotUseTheCallStackForDepth() throws {
    #if !os(WASI)
    let depth = 5_000
    // Swift itself releases nested values recursively, so they live on a thread with a
    // large stack. Only the inference runs on a small one.
    let hasPositions = try onThread(stackSize: 256 << 20) {
        var value = JSON.number(1)
        for _ in 0..<depth { value = .array([value]) }
        // Emptied here, so the small thread never holds the last reference.
        let sample = ThreadResult<JSON>()
        sample.result = .success(value)
        defer { _ = try? sample.take() }
        let raw = try onThread(stackSize: 128 << 10) {
            var options = JSONSchemaInferenceOptions(limits: .offline)
            options.limits[.maxDepth] = 15_000; options.tupleLimit = 1
            return try JSONSchemaInference.infer(from: [sample.result!.get()], options: options).raw
        }
        return raw.objectValue?["prefixItems"] != nil
    }
    #expect(hasPositions)
    #endif
}
#if !os(WASI)
private final class ThreadResult<Value: Sendable>: @unchecked Sendable {
    let finished = DispatchSemaphore(value: 0)
    var result: Result<Value, any Error>?
    func take() throws -> Value { defer { result = nil }; return try result!.get() }
}
/// Runs `body` on a thread of its own and waits for it.
private func onThread<Value: Sendable>(stackSize: Int, _ body: @escaping @Sendable () throws -> Value) throws -> Value {
    let shared = ThreadResult<Value>()
    let thread = Thread { shared.result = Result { try body() }; shared.finished.signal() }
    thread.stackSize = stackSize
    thread.start()
    shared.finished.wait()
    return try shared.take()
}
#endif

@Test func inferenceReadsAsyncSamples() async throws {
    let samples = try [json(#"{"a":1}"#), json(#"{"b":2}"#)]
    let stream = AsyncStream { continuation in samples.forEach { continuation.yield($0) }; continuation.finish() }
    let expected = try JSONSchemaInference.infer(from: samples).raw
    #expect(try await JSONSchemaInference.infer(from: stream).raw == expected)
}
