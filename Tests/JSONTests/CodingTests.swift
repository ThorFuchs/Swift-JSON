// SPDX-License-Identifier: Apache-2.0
import Testing
import Foundation
import JSON
private struct CodingSample: Codable, Equatable {
    let count: UInt64
    let name: String
    let flags: [Bool]
    let missing: Int?
    let bytes: Data
}
@Test func nativeCodingUsesValuesAndComposedBytes() throws {
    let model = CodingSample(count: UInt64.max, name: "e\u{301}", flags: [true, false], missing: nil, bytes: Data([0,1,255]))
    let value = try JSONValueEncoder().encode(model)
    #expect(try JSONValueDecoder().decode(CodingSample.self, from: value) == model)
    let bytes = try JSONWriter().encode(model)
    #expect(try JSONParser().decode(CodingSample.self, from: bytes) == model)
    #expect(try value.presence(of: "missing") == .absent)
    let exact = try JSONParser().parse(#"{"é":1,"é":2,"n":12345678901234567890123456789012345678901234567890}"#)
    #expect(try JSONValueEncoder().encode(exact) == exact)
    #expect(try JSONValueDecoder().decode(JSON.self, from: exact) == exact)
}
private struct PresenceSample: Codable {
    let value: JSONPresence<Int>
    enum CodingKeys: String, CodingKey { case value }
    init(_ value: JSONPresence<Int>) { self.value = value }
    init(from decoder: any Decoder) throws { value = try decoder.container(keyedBy: CodingKeys.self).decodePresence(Int.self, forKey: .value) }
    func encode(to encoder: any Encoder) throws { var c = encoder.container(keyedBy: CodingKeys.self); try c.encodePresence(value, forKey: .value) }
}
@Test func explicitKeyedPresenceIsObservable() throws {
    for state: JSONPresence<Int> in [.absent, .null, .value(4)] {
        let value = try JSONValueEncoder().encode(PresenceSample(state))
        #expect(try JSONValueDecoder().decode(PresenceSample.self, from: value).value == state)
    }
    #expect(throws: DecodingError.self) { try JSONValueDecoder().decode(PresenceSample.self, from: JSONParser().parse(#"{"value":"wrong"}"#)) }
}
private enum CallerFailure: Error { case expected }
private struct ThrowingModel: Encodable { func encode(to encoder: any Encoder) throws { throw CallerFailure.expected } }
@Test func userErrorsAndNumericFailuresPropagate() throws {
    #expect(throws: CallerFailure.self) { try JSONValueEncoder().encode(ThrowingModel()) }
    #expect(throws: EncodingError.self) { try JSONValueEncoder().encode(Double.infinity) }
    #expect(throws: DecodingError.self) { try JSONValueDecoder().decode(Int8.self, from: .number(128)) }
    #expect(throws: EncodingError.self) { try Foundation.JSONEncoder().encode(JSONNumber(parsing: "1e1000000")) }
}
private class BaseModel: Codable {
    var base: Int = 7
    enum CodingKeys: String, CodingKey { case base }
    init() {}
    required init(from decoder: any Decoder) throws { base = try decoder.container(keyedBy: CodingKeys.self).decode(Int.self, forKey: .base) }
    func encode(to encoder: any Encoder) throws { var c = encoder.container(keyedBy: CodingKeys.self); try c.encode(base, forKey: .base) }
}
private final class DerivedModel: BaseModel {
    var derived: String = "value"
    enum Keys: String, CodingKey { case derived }
    override init() { super.init() }
    required init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self); derived = try c.decode(String.self, forKey: .derived)
        try super.init(from: c.superDecoder())
    }
    override func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self); try c.encode(derived, forKey: .derived); try super.encode(to: c.superEncoder())
    }
}
@Test func superCodingAndNonSendableModelsWorkSynchronously() throws {
    let encoded = try JSONValueEncoder().encode(DerivedModel())
    let report = try JSONValueDecoder().decodeWithReport(DerivedModel.self, from: encoded)
    #expect(report.result.base == 7 && report.result.derived == "value")
}
/// Encoders a model keeps and writes into after its encode(to:) returned.
private final class EncoderStash { var encoders: [any Encoder] = [] }
private struct DeferredValue: Encodable {
    let stash: EncoderStash
    func encode(to encoder: any Encoder) throws { stash.encoders.append(encoder) }
}
private struct DeferredHolder: Encodable {
    enum Keys: String, CodingKey { case a, b, list }
    func encode(to encoder: any Encoder) throws {
        let stash = EncoderStash()
        var keyed = encoder.container(keyedBy: Keys.self)
        try keyed.encode(DeferredValue(stash: stash), forKey: .a)
        try keyed.encode(DeferredValue(stash: stash), forKey: .b)
        var list = keyed.nestedUnkeyedContainer(forKey: .list)
        try list.encode(DeferredValue(stash: stash)); try list.encode(DeferredValue(stash: stash))
        for (index, kept) in stash.encoders.enumerated() {
            var single = kept.singleValueContainer(); try single.encode(index)
        }
        let paths = stash.encoders.map { $0.codingPath.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: ".") }
        #expect(paths == ["a", "b", "list.0", "list.1"], "\(paths)")
    }
}
@Test func childEncodersKeptByModelsAreNeverReused() throws {
    // Finished child encoders are reused for the next sibling only when nothing kept them.
    let expected = Data(#"{"a":0,"b":1,"list":[2,3]}"#.utf8)
    #expect(try JSONWriter().encode(DeferredHolder()) == expected)
    #expect(try JSONWriter().write(JSONValueEncoder().encode(DeferredHolder())) == expected)
}
@Test func dateStrategiesAndCumulativeFacadeLimits() throws {
    let date = Date(timeIntervalSince1970: 1234.5)
    for strategy in [JSONCodingOptions.DateStrategy.deferredToDate, .secondsSince1970, .iso8601] {
        let coding = JSONCodingOptions(dateStrategy: strategy)
        let encoded = try JSONValueEncoder(options: coding).encode(date)
        #expect(try JSONValueDecoder(options: coding).decode(Date.self, from: encoded) == date)
    }
    var limits = JSONLimits.balanced; limits[.workUnits] = 4
    #expect(throws: JSONFailure.self) { try JSONWriter(options: .init(limits: limits)).encode([1,2,3]) }
}
private struct UserInfoModel: Codable {
    let observed: String
    static let key = CodingUserInfoKey(rawValue: "trace")!
    init(from decoder: any Decoder) throws { observed = decoder.userInfo[Self.key] as? String ?? "missing" }
    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer(); try container.encode(encoder.userInfo[Self.key] as? String ?? "missing")
    }
}
@Test func boundedUserInfoAndBothComposedProfilesApply() throws {
    let coding = JSONCodingOptions(userInfo: [UserInfoModel.key: "visible"])
    let model = try JSONValueDecoder(options: coding).decode(UserInfoModel.self, from: .null)
    #expect(model.observed == "visible")
    #expect(try JSONValueEncoder(options: coding).encode(model) == "visible")
    var limits = JSONLimits.balanced; limits[.stringBytes] = 1
    #expect(throws: JSONFailure.self) { try JSONWriter().encode("long", coding: .init(limits: limits)) }
    #expect(throws: JSONFailure.self) { try JSONParser().decode(String.self, from: Data(#""long""#.utf8), coding: .init(limits: limits)) }
    limits = .balanced; limits[.keyBytes] = 1
    #expect(throws: JSONFailure.self) { try JSONValueDecoder(options: .init(limits: limits, userInfo: [UserInfoModel.key: "visible"])).decode(UserInfoModel.self, from: .null) }
}

@Test func nativeJSONKeyFingerprintSharesTheDecoderWorkBudget() throws {
    let value = JSON.string(String(repeating: "a",count: 64))
    let text = try JSONValueDecoder().decodeWithReport(String.self,from: value)
    let key = try JSONValueDecoder().decodeWithReport(JSONKey.self,from: value)
    #expect(key.result.string == text.result)
    #expect(key.statistics[.workUnits] > text.statistics[.workUnits])
    var limits = JSONLimits.balanced; limits[.workUnits] = text.statistics[.workUnits] + 1
    #expect(try JSONValueDecoder(options: .init(limits: limits)).decode(String.self,from: value) == text.result)
    #expect(throws: JSONFailure.self) { try JSONValueDecoder(options: .init(limits: limits)).decode(JSONKey.self,from: value) }
}

@Test func nativeBase64CoversAllOctetsPaddingMalformedInputAndWorkLimits() throws {
    let bytes = Array(UInt8.min...UInt8.max)
    for count in 0...bytes.count {
        let data = Data(bytes.prefix(count)), encoded = try JSONValueEncoder().encode(data)
        #expect(encoded.stringValue == data.base64EncodedString())
        #expect(try JSONValueDecoder().decode(Data.self,from: encoded) == data)
    }
    for text in ["YQ", "YQ=", "=Q==", "Y=Q=", "YQ==YQ==", "YQ==\n", "é===", "!!!!"] {
        #expect(throws: DecodingError.self) { try JSONValueDecoder().decode(Data.self,from: .string(text)) }
    }
    var limits = JSONLimits.balanced; limits[.stringBytes] = 3
    #expect(throws: JSONFailure.self) { try JSONValueEncoder(options: .init(limits: limits)).encode(Data([1])) }
    let baseline = try JSONValueDecoder().decodeWithReport(Data.self,from: "YQ==")
    #expect(baseline.result == Data([97]) && baseline.statistics[.workUnits] > 4)
    limits = .balanced; limits[.workUnits] = 5
    #expect(throws: JSONFailure.self) { try JSONValueDecoder(options: .init(limits: limits)).decode(Data.self,from: "YQ==") }
}

@Test func fixedISO8601StrategiesRejectUnboundedDatesAndTexts() throws {
    let options = JSONCodingOptions(dateStrategy: .iso8601)
    #expect(throws: EncodingError.self) { try JSONValueEncoder(options: options).encode(Date(timeIntervalSince1970: .infinity)) }
    #expect(throws: EncodingError.self) { try JSONValueEncoder(options: options).encode(Date(timeIntervalSince1970: 253_402_300_800)) }
    #expect(throws: DecodingError.self) { try JSONValueDecoder(options: options).decode(Date.self,from: .string(String(repeating: "1",count: 1000))) }
}

@Test func stringDictionaryProjectionRejectsScalarCollisions() throws {
    let exact = try JSONParser().parse(#"{"é":1,"é":2}"#)
    #expect(try JSONValueDecoder().decode(JSON.self, from: exact) == exact)
    #expect(throws: DecodingError.self) {
        try JSONValueDecoder().decode([String: Int].self, from: exact)
    }
    #expect(try JSONValueDecoder().decode([String: Int].self, from: JSONParser().parse(#"{"a":1,"b":2}"#)) == ["a":1,"b":2])
    let object = try #require(exact.objectValue)
    #expect(try JSONValueEncoder().encode(object) == exact)
    #expect(try JSONValueDecoder().decode(JSONObject.self, from: exact) == object)
    #expect(throws: DecodingError.self) { try JSONValueDecoder().decode(JSONObject.self, from: .null) }
}

private struct SpellingProjection: Decodable {
    enum Keys: String, CodingKey { case composed = "é" }
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        for key in container.allKeys { _ = try container.decode(Int.self, forKey: key) }
    }
}
@Test func codingKeyEnumerationRejectsChangedScalarSpelling() throws {
    #expect(throws: DecodingError.self) {
        try JSONValueDecoder().decode(SpellingProjection.self, from: JSONParser().parse(#"{"é":2}"#))
    }
    _ = try JSONValueDecoder().decode(SpellingProjection.self, from: JSONParser().parse(#"{"é":2}"#))
}

/// Hides an element type from the encoder's scalar-array shortcut.
private struct Opaque<T: Encodable>: Encodable {
    let value: T
    func encode(to encoder: any Encoder) throws { var c = encoder.singleValueContainer(); try c.encode(value) }
}
private struct ScalarArrays: Encodable {
    var doubles: [Double], ints: [Int], strings: [String], bools: [Bool], floats: [Float], longs: [Int64]
    var nested: [[Double]]
    let opaque: Bool
    enum Keys: String, CodingKey { case doubles, ints, strings, bools, floats, longs, nested }
    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        func put<T: Encodable>(_ values: [T], _ key: Keys) throws {
            if opaque { try c.encode(values.map(Opaque.init), forKey: key) } else { try c.encode(values, forKey: key) }
        }
        try put(doubles, .doubles); try put(ints, .ints); try put(strings, .strings)
        try put(bools, .bools); try put(floats, .floats); try put(longs, .longs)
        if opaque { try c.encode(nested.map { $0.map(Opaque.init) }, forKey: .nested) } else { try c.encode(nested, forKey: .nested) }
    }
}
@Test func scalarArrayShortcutMatchesElementwiseEncoding() throws {
    // Direct scalar arrays must write the same bytes and fail the same ceilings as
    // the element-by-element path; only work totals may differ.
    var seed: UInt64 = 0x5CA1_A2
    func next(_ bound: Int) -> Int {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Int((seed >> 33) % UInt64(bound))
    }
    let metrics: [JSONResourceMetric] = [.maxDepth, .arrayItems, .nodes, .stringBytes, .aggregateTextBytes]
    var failures = 0
    for round in 0..<600 {
        func count() -> Int { next(4) == 0 ? 0 : next(6) }
        var model = ScalarArrays(
            doubles: (0..<count()).map { _ in [0.1, -2.5e300, 5e-324, 1.0, 123456.789][next(5)] },
            ints: (0..<count()).map { _ in [0, -1, Int.max, Int.min, 42][next(5)] },
            strings: (0..<count()).map { _ in ["", "a\"b", "é\n", "\u{1}x"][next(4)] },
            bools: (0..<count()).map { _ in next(2) == 0 },
            floats: (0..<count()).map { _ in [Float(0.1), -3, .leastNonzeroMagnitude][next(3)] },
            longs: (0..<count()).map { _ in [Int64.min, 7][next(2)] },
            nested: (0..<count()).map { _ in (0..<count()).map { Double($0) } },
            opaque: false)
        if round % 7 == 0, !model.doubles.isEmpty { model.doubles[0] = .nan }
        var options = JSONCodingOptions()
        if round % 2 == 0 {
            var limits = JSONLimits.balanced
            let metric = metrics[next(metrics.count)]
            limits[metric] = UInt64(metric == .maxDepth ? next(4) : next(30))
            guard (try? limits.validate()) != nil else { continue }
            options.limits = limits
        }
        func run(opaque: Bool, writer: Bool) -> String {
            var copy = model; copy = ScalarArrays(doubles: copy.doubles, ints: copy.ints, strings: copy.strings, bools: copy.bools,
                                                  floats: copy.floats, longs: copy.longs, nested: copy.nested, opaque: opaque)
            do {
                let bytes = writer ? try JSONWriter().encode(copy, coding: options)
                                   : try JSONWriter().write(JSONValueEncoder(options: options).encode(copy))
                return String(decoding: bytes, as: UTF8.self)
            } catch let error as JSONFailure {
                // Usage at failure may differ: a finished array is admitted in one step.
                failures += 1; return "failure \(error.code) \(error.resource.map { "\($0.metric) \($0.limit)" } ?? "")"
            }
            catch let error as EncodingError {
                failures += 1
                if case .invalidValue(_, let context) = error { return "invalid \(context.codingPath.map { $0.intValue.map(String.init) ?? $0.stringValue })" }
                return "encoding"
            } catch { return "other \(error)" }
        }
        for writer in [false, true] {
            let direct = run(opaque: false, writer: writer), elementwise = run(opaque: true, writer: writer)
            #expect(direct == elementwise, "round \(round) writer \(writer) options \(options.limits)")
        }
    }
    #expect(failures > 50)
}
@Test func ownedArrayAdmissionChargesEachElementAlike() throws {
    // Scalar-only arrays are admitted in place; each element must retain what it
    // retains when a nested element sends the array through the traversal stack.
    func retained(_ value: JSON) throws -> UInt64 {
        var meter = try JSONWorkMeter(limits: .offline, domain: .coding)
        try JSONAdmission.value(value, meter: &meter, owned: true)
        return meter.used(.retainedBytes)
    }
    let elements: [JSON] = [.null, .boolean(true), .string("ab"), .number(JSONNumber(integer: 12_345))]
    for element in elements {
        let flat = try retained(.array([element, element])) - retained(.array([element]))
        let mixed = try retained(.array([element, element, .array([])])) - retained(.array([element, .array([])]))
        #expect(flat == mixed, "\(element)")
        #expect(flat >= JSONLogicalWeights.arraySlot + JSONLogicalWeights.node)
    }
}
@Test func linearKeySearchChargesOneUnitPerComparedEntry() throws {
    // The small-index search charges in bulk; the total must equal one unit per
    // compared entry plus the text comparison of each fingerprint hit.
    for mask: UInt64 in [.max, 0b11, 0] {
        var index = JSONExactKeyIndex(fingerprintMask: mask)
        var setup = try JSONWorkMeter(limits: .offline, domain: .coding)
        let keys = (0..<20).map { JSONKey("key\($0)") }
        for (position, key) in keys.enumerated() { try index.insertAbsent(key, position: position, meter: &setup) }
        for probe in keys + [JSONKey("absent"), JSONKey("key1x")] {
            var expected = try JSONWorkMeter(limits: .offline, domain: .coding)
            for entry in keys {
                try expected.work()
                if entry.fingerprint & mask == probe.fingerprint & mask,
                   try JSONComparison.textEquals(entry.string, probe.string, meter: &expected) { break }
            }
            var meter = try JSONWorkMeter(limits: .offline, domain: .coding)
            let found = try index.find(probe, meter: &meter)
            #expect(found == keys.firstIndex(of: probe))
            #expect(meter.used(.workUnits) == expected.used(.workUnits), "mask \(mask) probe \(probe.string)")
        }
    }
}
