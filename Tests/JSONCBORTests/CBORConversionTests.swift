// SPDX-License-Identifier: Apache-2.0
import Testing
import JSON
import JSONCBOR

@Suite struct CBORConversionTests {
    /// A JSON number, the diagnostic notation of its CBOR form, and what the other policies do.
    @Test(arguments: [
        ("0", "0", "0", "0"), ("-0.0", "0", "0", "0"), ("2.0", "2", "2", "2"), ("1e3", "1000", "1000", "1000"),
        ("18446744073709551615", "18446744073709551615", "18446744073709551615", "18446744073709551615"),
        ("-18446744073709551616", "-18446744073709551616", "-18446744073709551616", "-18446744073709551616"),
        ("18446744073709551616", "2(h'010000000000000000')", "error", "1.8446744073709552e+19"),
        ("-18446744073709551617", "3(h'010000000000000000')", "error", "-1.8446744073709552e+19"),
        ("100000000000000000000", "2(h'056bc75e2d63100000')", "1e+20", "1e+20"),
        ("0.1", "0.1", "0.1", "0.1"), ("-1.5", "-1.5", "-1.5", "-1.5"), ("1e300", "1e+300", "1e+300", "1e+300"),
        ("3.141592653589793238", "4([-18, 3141592653589793238])", "error", "3.141592653589793"),
        ("0.12345678901234567890123", "4([-23, 2(h'029d42b64e76714244cb')])", "error", "0.12345678901234568"),
        ("1e400", "4([400, 1])", "error", "error"), ("-1e-400", "4([-400, -1])", "error", "-0.0")
    ])
    func numbers(_ text: String, _ exact: String, _ refusing: String, _ rounded: String) throws {
        let json = JSON.number(try number(text))
        func form(_ policy: CBORFromJSONOptions.NumberPolicy) -> String {
            (try? CBOR(json, options: .init(numbers: policy)).description) ?? "error"
        }
        #expect(form(.exact) == exact); #expect(form(.refusing) == refusing); #expect(form(.rounded) == rounded)
        let item = try CBOR(json)
        #expect(try JSON(item) == json)
        #expect(try JSON(CBOR.parse(item.encoded())) == json)
        #expect(try CBOR.parse(item.encoded(options: .deterministic), options: .deterministic) == item)
    }

    /// Big integers of every length around the limb borders, compared with the decimal text.
    @Test func bigIntegers() throws {
        for digits in 1...60 {
            for text in [String(repeating: "9", count: digits), "1" + String(repeating: "0", count: digits), "1" + String(repeating: "0", count: digits) + "1"] {
                for sign in ["", "-"] {
                    let json = JSON.number(try number(sign + text))
                    let item = try CBOR(json)
                    #expect(item.number?.description == nil || JSON.number(item.number!) == json)
                    #expect(try JSON(item) == json)
                }
            }
        }
        for power in stride(from: 1, to: 127, by: 1) {
            let value = Int128(1) << Int128(power)
            for value in [value - 1, value, -value, -value - 1] {
                let item = try CBOR(.number(number(String(value))))
                #expect(item.number == JSONNumber(integer: value) || item.number?.description == String(value))
                #expect(CBORInteger(exactly: value).map { .integer($0) } ?? item == item)
            }
        }
    }

    @Test(arguments: [("c5820118ff", "510"), ("c5823863 01", "7.888609052210118054117285652827862296732064351090230047702789306640625e-31"),
                      ("c5820a20", "-1024"), ("c5822021", "-1"), ("c482390000 00", "0"), ("c482004100", "nil"), ("c482f90000 01", "nil"), ("c481 01", "nil"),
                      ("c26161", "nil"), ("f97e00", "nil"), ("6131", "nil"), ("c240", "0"), ("c340", "-1"), ("c4820219 03e8", "100000")])
    func exactNumber(_ encoded: String, _ expected: String) throws {
        let item = try CBOR.parse(bytes(encoded))
        #expect(item.number == (expected == "nil" ? nil : try number(expected)))
    }

    @Test func numbersStayBounded() throws {
        // Four bytes of input that would fill gigabytes when written out.
        for encoded in ["c5821a7fffffff01", "c5823a7fffffff01", "c4821b7fffffffffffffff01", "c4823bffffffffffffffff01"] {
            let item = try CBOR.parse(bytes(encoded))
            #expect(item.number == nil)
            #expect { try item.exactNumber() } throws: { ($0 as? JSONFailure)?.category == .resource }
        }
        let large = CBOR.tagged(2, .bytes([UInt8](repeating: 0xFF, count: 10_000)))
        #expect { try JSON(large) } throws: { ($0 as? JSONFailure)?.resource?.metric == .numberDigits }
        #expect { try CBOR.text("1").exactNumber() } throws: { ($0 as? JSONFailure)?.code == .wrongKind }
        #expect { try CBOR.float(.nan).exactNumber() } throws: { ($0 as? JSONFailure)?.code == .unrepresentableFloat }
    }

    @Test func decimalFractions() throws {
        #expect(try CBOR.decimalFraction(number("273.15")) == .tagged(4, [-2, 27315]))
        #expect(hex(try CBOR.decimalFraction(number("273.15")).encoded()) == "c48221196ab3")
        #expect(try CBOR.decimalFraction(0) == .tagged(4, [0, 0]))
        #expect(try CBOR.decimalFraction(number("1000")) == .tagged(4, [3, 1]))
    }

    @Test func documents() throws {
        let json: JSON = ["name": "Ada", "tags": ["math", nil, true], "nested": ["a": [:], "b": [], "é": jsonTenth]]
        let item = try CBOR(json)
        #expect(item == ["name": "Ada", "tags": ["math", nil, true], "nested": ["a": [:], "b": [], "é": 0.1]])
        let back = try JSON(item)
        #expect(back.description == json.description)
    }

    /// The value inside `{"a": [_]}`, the code of its refusal, and its substitute.
    @Test(arguments: [
        ("43010203", JSONFailure.Code.unrepresentableBytes, #""AQID""#), ("41ff", .unrepresentableBytes, #""_w""#), ("42fbff", .unrepresentableBytes, #""-_8""#),
        ("d64200ff", .unrepresentableTag, #""AP8=""#), ("d6 41ff", .unrepresentableTag, #""/w==""#), ("d74200af", .unrepresentableTag, #""00AF""#), ("d541ff", .unrepresentableTag, #""_w""#),
        // The tag reaches all bytes below it, up to another such tag.
        ("d7 82 41ff a1 6162 d5 41ff", .unrepresentableTag, #"["FF",{"b":"_w"}]"#), ("40", .unrepresentableBytes, #""""#),
        ("c11a514b67b0", .unrepresentableTag, "1363896240"), ("f7", .unrepresentableSimpleValue, "null"), ("f8ff", .unrepresentableSimpleValue, "null"),
        ("f97e00", .unrepresentableFloat, "null"), ("f9fc00", .unrepresentableFloat, "null"),
        ("a1 01 02", .unrepresentableKey, #"{"1":2}"#), ("a1 20 02", .unrepresentableKey, #"{"-1":2}"#)
    ])
    func substitutes(_ encoded: String, _ code: JSONFailure.Code, _ substitute: String) throws {
        let item: CBOR = ["a": [0, try CBOR.parse(bytes(encoded))]]
        do { _ = try JSON(item); Issue.record("Expected a failure") } catch let failure as JSONAccessFailure {
            #expect(failure.cause.code == code); #expect(failure.path == [.key("a"), .index(1)])
        }
        #expect(try JSON(item, options: .substituting).description == #"{"a":[0,\#(substitute)]}"#)
    }

    @Test func refusedEvenWithSubstitutes() throws {
        #expect { try JSON([1: 1, "1": 2], options: .substituting) } throws: { ($0 as? JSONAccessFailure)?.cause.code == .duplicateKey }
        #expect { try JSON([[1]: 1], options: .substituting) } throws: { ($0 as? JSONAccessFailure)?.cause.code == .unrepresentableKey }
        #expect { try JSON(.tagged(4, 1), options: .substituting) } throws: { ($0 as? JSONAccessFailure)?.cause.code == .invalidNumber }
    }
    @Test func numberTagsNeedNoOption() throws {
        #expect(try JSON(.tagged(.selfDescribedCBOR, [.tagged(4, [-2, 27315])])).description == "[273.15]")
        #expect(try JSON(.tagged(21, 1), options: .init(tags: .dropTag)) == 1)
        #expect(try JSON(.tagged(21, .bytes([255])), options: .init(bytes: .text)) == "_w")
    }
}
