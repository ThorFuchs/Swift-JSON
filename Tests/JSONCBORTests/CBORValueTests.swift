// SPDX-License-Identifier: Apache-2.0
import Testing
import JSON
import JSONCBOR

@Suite struct CBORValueTests {
    @Test func kindsStayApart() throws {
        let map: CBOR = [1: "integer", 1.0: "float", "1": "text", .bytes([0x31]): "bytes", .tagged(9, 1): "tag",
                         .simple(CBORSimpleValue(rawValue: 1)!): "simple", [1]: "array", [1: 1]: "map", true: "true", nil: "null"]
        #expect(map.mapValue?.count == 10)
        #expect(map[1] == "integer"); #expect(map[1.0] == "float"); #expect(map["1"] == "text"); #expect(map[[1: 1]] == "map")
        #expect(map[2] == nil); #expect(CBOR.array([5])[0] == nil)
        #expect(try CBOR.parse(map.encoded()) == map)
    }
    @Test func canonicallyEquivalentTextIsDifferent() throws {
        let map: CBOR = ["\u{e9}": 1, "e\u{301}": 2]
        #expect(map["e\u{301}"] == 2)
        #expect(CBOR.text("\u{e9}") != .text("e\u{301}"))
    }
    @Test func mapEqualityIgnoresOrder() throws {
        let keys = (0..<20).map { CBOR.integer(CBORInteger($0)) }
        for count in [3, 8, 9, 20] {
            let entries = keys.prefix(count).map { CBORMap.Entry(key: $0, value: "v") }
            let forward = try CBORMap(entries), backward = try CBORMap(entries.reversed())
            #expect(forward == backward); #expect(forward.hashValue == backward.hashValue)
            var changed = backward; changed.updateValue("w", forKey: 0)
            #expect(changed != forward); #expect(changed.count == count)
            #expect { try CBORMap(entries + [entries[0]]) } throws: { ($0 as? JSONFailure)?.code == .duplicateKey }
        }
    }
    @Test func editingAcrossTheIndexThreshold() {
        var map = CBORMap()
        for number in 0..<30 { map.updateValue(.integer(CBORInteger(number)), forKey: .integer(CBORInteger(number))) }
        #expect(map.entries.map(\.value) == (0..<30).map { .integer(CBORInteger($0)) })
        for number in stride(from: 0, to: 30, by: 2) { #expect(map.removeValue(forKey: .integer(CBORInteger(number))) != nil) }
        #expect(map.removeValue(forKey: 0) == nil)
        for number in 0..<30 { #expect((map[.integer(CBORInteger(number))] != nil) == (number % 2 == 1)) }
        for number in stride(from: 1, to: 28, by: 2) { map.removeValue(forKey: .integer(CBORInteger(number))) }
        #expect(map == [29: 29])
    }
    @Test func integers() {
        #expect(CBORInteger(exactly: Int128(UInt64.max) + 1) == nil)
        #expect(CBORInteger(exactly: -2 - Int128(UInt64.max)) == nil)
        #expect(CBORInteger(Int64.min).value == Int128(Int64.min))
        #expect(CBORInteger(-1) < CBORInteger(0)); #expect(CBORInteger(-2) < -1)
        #expect(Int8(exactly: CBORInteger(-128)) == -128); #expect(Int8(exactly: CBORInteger(128)) == nil)
        #expect(UInt64(exactly: CBORInteger(UInt64.max)) == .max)
        #expect(CBORSimpleValue(rawValue: 24) == nil); #expect(CBORSimpleValue(rawValue: 31) == nil)
    }
    @Test func accessors() {
        #expect(CBOR.tagged(1, .tagged(2, 3)).untagged == 3)
        #expect(CBOR.null.isNull); #expect(!CBOR.undefined.isNull); #expect(CBOR.boolean(true).booleanValue == true)
        #expect((1 as CBOR).floatValue == nil); #expect(CBOR.undefined.booleanValue == nil)
        if case .integer(-7)? = ([3: -7] as CBOR)[3] {} else { Issue.record("Patterns with literals should match") }
    }
}
