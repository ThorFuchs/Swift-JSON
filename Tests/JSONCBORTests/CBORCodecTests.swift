// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import JSON
import JSONCBOR

@Suite struct CBORCodecTests {
    @Test(arguments: [
        ("", JSONFailure.Code.unexpectedEOF, 0), ("18", .unexpectedEOF, 1), ("1b00000000", .unexpectedEOF, 5),
        ("44010203", .unexpectedEOF, 4), ("7bffffffffffffffff", .unexpectedEOF, 9), ("8201", .unexpectedEOF, 2),
        ("9bffffffffffffffff", .unexpectedEOF, 9), ("bb7fffffffffffffff", .unexpectedEOF, 9), ("bbffffffffffffffff", .unexpectedEOF, 9),
        ("9f01", .unexpectedEOF, 2), ("c1", .unexpectedEOF, 1), ("5f4101", .unexpectedEOF, 3),
        // Reserved additional information, and indefinite lengths where there are none.
        ("1c", .invalidSyntax, 0), ("5d", .invalidSyntax, 0), ("fe", .invalidSyntax, 0), ("1f", .invalidSyntax, 0),
        ("3f", .invalidSyntax, 0), ("df00ff", .invalidSyntax, 0),
        // Simple values below 32 in two bytes.
        ("f800", .invalidSyntax, 0), ("f818", .invalidSyntax, 0), ("f81f", .invalidSyntax, 0),
        // A break without an indefinite item, in a definite one, after a tag and after a key.
        ("ff", .invalidSyntax, 0), ("81ff", .invalidSyntax, 1), ("9fc1ff", .invalidSyntax, 2), ("a1ff00", .invalidSyntax, 1),
        ("bf01ff", .invalidSyntax, 2),
        // Chunks of another type and nested indefinite chunks.
        ("5f6161ff", .invalidSyntax, 1), ("7f4161ff", .invalidSyntax, 1), ("7f7f6161ffff", .invalidSyntax, 1), ("5f00ff", .invalidSyntax, 1),
        // UTF-8: a lone continuation, a surrogate, an overlong form, and a scalar split over two chunks.
        ("6180", .invalidUTF8, 1), ("63eda080", .invalidUTF8, 1), ("62c080", .invalidUTF8, 1), ("7f61c361bcff", .invalidUTF8, 2),
        ("a20102 0103", .duplicateKey, 0), ("bf 616101 616102 ff", .duplicateKey, 0), ("81a2 f90000 01 f98000 02", .duplicateKey, 1),
        ("0000", .trailingData, 1)
    ])
    func malformed(_ encoded: String, _ code: JSONFailure.Code, _ offset: UInt64) {
        let failure = readFailure(encoded)
        #expect(failure?.code == code)
        #expect(failure?.location?.byteOffset == offset)
        #expect(failure?.category == .syntax)
    }

    /// Every input of up to two bytes, and every head followed by zeros, ends in a value
    /// or a failure, and what was read is written and read again without a change.
    @Test func everyShortInput() throws {
        func check(_ input: [UInt8]) throws {
            guard let (item, count) = try? CBORParser().parsePrefix(input) else { return }
            #expect(count <= input.count)
            let written = try item.encoded()
            #expect(written.count <= count)
            #expect(try CBOR.parse(written) == item)
        }
        for first in UInt8.min ... .max {
            try check([first])
            for second in UInt8.min ... .max { try check([first, second]) }
            try check([first] + [UInt8](repeating: 0, count: 40))
        }
    }

    /// Half and single precision against the standard library's own conversion.
    @Test func everyHalfPrecisionValue() throws {
        for bits in UInt16.min ... .max {
            let input = [0xF9, UInt8(bits >> 8), UInt8(bits & 0xFF)]
            let item = try CBOR.parse(input), value = try #require(item.floatValue)
            let exponent = Int(bits >> 10) & 31, fraction = Double(bits & 1023)
            if exponent == 31 { #expect(fraction == 0 ? value.isInfinite : value.isNaN) } else {
                let magnitude = exponent == 0 ? fraction * 0x1p-24 : Double(sign: .plus, exponent: exponent - 25, significand: 1024 + fraction)
                #expect(value.magnitude == magnitude)
            }
            #expect(value.sign == (bits >> 15 == 1 ? .minus : .plus))
            #expect(try [UInt8](item.encoded()) == input)
        }
    }

    @Test(arguments: [
        (0x1p-25, 5), (0x1p-24, 3), (0x1.8p-24, 5), (0x1p-14, 3), (65504.0, 3), (65505.0, 5), (65536.0, 5), (0x1p-149, 5), (0x1p-150, 9),
        (Double(Float.greatestFiniteMagnitude), 5), (Double.greatestFiniteMagnitude, 9), (16777217.0, 9), (0.1, 9), (2049.0, 5), (2050.0, 3)
    ])
    func shortestFloat(_ value: Double, _ length: Int) throws {
        for value in [value, -value] {
            let written = try CBOR.float(value).encoded()
            #expect(written.count == length)
            #expect(try CBOR.parse(written, options: .deterministic).floatValue == value)
        }
    }

    @Test func nanPayloads() throws {
        for input in ["f97e01", "f97c01", "fa7f800001", "fb7ff0000000000001", "fbfff8000000000000", "f9fe00"] {
            let item = try CBOR.parse(bytes(input))
            #expect(item == item)
            let written = hex(try item.encoded())
            #expect(written == (input == "fbfff8000000000000" ? "f9fe00" : input))
        }
        #expect(CBOR.float(.nan) != CBOR.float(.signalingNaN))
    }

    @Test(arguments: ["1817", "190018", "1a0000ffff", "1b00000000ffffffff", "5800", "780161", "9801 00", "b80100 00", "d80100",
                      "fa3fc00000", "fb3ff8000000000000", "9fff", "bfff", "5fff", "7fff", "a2 02 00 01 00",
                      // Big integers with a leading zero, and one that fits a plain integer.
                      "c24a00010000000000000000", "c24101", "c348ffffffffffffffff"])
    func nondeterministic(_ encoded: String) throws {
        let item = try CBOR.parse(bytes(encoded.replacingOccurrences(of: "78016161", with: "780161")
            .replacingOccurrences(of: "780161", with: "780161")))
        #expect(readFailure(encoded.replacingOccurrences(of: "780161", with: "780161"), .deterministic)?.code == .nondeterministicCBOR)
        let written = try item.encoded(options: .deterministic)
        _ = try CBOR.parse(written, options: .deterministic)
    }

    @Test func deterministicKeysMustStayDifferent() throws {
        // Two keys of the generic data model that both have the shortest form 01.
        let map: CBOR = [1: "a", .tagged(2, .bytes([1])): "b"]
        #expect(try CBOR.parse(map.encoded()) == map)
        #expect { try map.encoded(options: .deterministic) } throws: { ($0 as? JSONFailure)?.code == .duplicateKey }
    }

    @Test func prefix() throws {
        let input = bytes("a10203") + [0xFF, 0xFF]
        let (value, count) = try CBORParser().parsePrefix(input)
        #expect(value == [2: 3]); #expect(count == 3)
        #expect(try CBORParser().parsePrefix(Data(input)[1...]).value == 2)
        #expect(try CBOR.parse(Data([9]) + bytes("0a")[...].dropFirst(1)) == 9)
    }

    @Test func limits() throws {
        func code(_ metric: JSONResourceMetric, _ limit: UInt64, _ body: (JSONLimits) throws -> Void) -> JSONResourceMetric? {
            var limits = JSONLimits.balanced; limits[metric] = limit
            do { try body(limits); return nil } catch { return (error as? JSONFailure)?.resource?.metric }
        }
        let cases: [(JSONResourceMetric, UInt64, CBOR)] = [
            (.maxDepth, 2, [[1: .tagged(9, 1)]]), (.nodes, 3, [1, 2, 3]), (.arrayItems, 2, [1, 2, 3]), (.objectMembers, 1, [1: 1, 2: 2]),
            (.stringBytes, 2, "abc"), (.stringBytes, 2, .bytes([1, 2, 3])), (.keyBytes, 1, ["ab": 1]), (.aggregateTextBytes, 3, ["ab", "cd"])
        ]
        for (metric, limit, item) in cases {
            let encoded = try item.encoded()
            #expect(code(metric, limit) { _ = try CBOR.parse(encoded, options: .init(limits: $0)) } == metric)
            #expect(code(metric, limit) { _ = try item.encoded(options: .init(limits: $0)) } == metric)
            #expect(code(metric, limit) { var encoder = CBOR.Encoder(); encoder.limits = $0; _ = try encoder.encode(item) } == metric)
            #expect(code(metric, limit + 1) { _ = try CBOR.parse(encoded, options: .init(limits: $0)) } == nil)
            #expect(code(metric, limit + 1) { _ = try item.encoded(options: .init(limits: $0)) } == nil)
        }
        #expect(code(.inputBytes, 2) { _ = try CBOR.parse(bytes("820102"), options: .init(limits: $0)) } == .inputBytes)
        #expect(code(.outputBytes, 2) { _ = try CBOR.array([1, 2]).encoded(options: .init(limits: $0)) } == .outputBytes)
        #expect(code(.arrayItems, 2) { _ = try CBOR.parse(bytes("9f010203ff"), options: .init(limits: $0)) } == .arrayItems)
        #expect(code(.workUnits, 5) { _ = try CBOR.parse(bytes("820102"), options: .init(limits: $0)) } == .workUnits)
    }

    @Test func cancellation() async {
        let task = Task { () -> JSONFailure? in
            withUnsafeCurrentTask { $0?.cancel() }
            return readFailure("00")
        }
        #expect(await task.value?.isCancellation == true)
    }

    @Test func reorderedIndexedMapsKeepExactKeyEquality() throws {
        let entries = (0..<32).map { CBORMap.Entry(key: .integer(CBORInteger($0)), value: .boolean($0 % 2 == 0)) }
        let first = try CBORMap(entries)
        let second = try CBORMap(entries.reversed())
        #expect(first == second)
        #expect(CBOR.map(first).hashValue == CBOR.map(second).hashValue)
        var changed = second
        changed.updateValue(.null, forKey: 17)
        #expect(first != changed)
        let keyed = try CBORMap([.init(key: .map(first), value: 42)])
        #expect(keyed[.map(second)] == 42)
    }

    /// The deepest value the offline limits allow, on a thread as small as Swift's workers on macOS.
    @Test func deepValuesFitSmallStacks() throws {
        final class Box: @unchecked Sendable { var failure: String? }
        let box = Box(), done = DispatchSemaphore(value: 0)
        let thread = Thread {
            defer { done.signal() }
            // A signal aborts the process before Swift Testing can emit a failure
            // event. Log the phase synchronously to stderr in this test so
            // that a small-stack crash identifies the operation, not just the suite.
            func phase(_ name: String, opening: [UInt8], depth: Int) {
                FileHandle.standardError.write(Data("CBOR small stack: \(opening) depth=\(depth) phase=\(name)\n".utf8))
            }
            do {
                for opening in [[0x81], [0xA1, 0x00], [0xC9], [0xA1]] as [[UInt8]] {
                    // The last form nests in the key, which takes more frames for each level.
                    let isKey = opening == [0xA1], depth = isKey ? 128 : 256
                    let input = [UInt8]((0..<depth).flatMap { _ in opening }) + [1] + [UInt8](repeating: 1, count: isKey ? depth : 0)
                    phase("parse", opening: opening, depth: depth)
                    let item = try CBOR.parse(input, options: .init(limits: .offline))
                    phase("deterministic write", opening: opening, depth: depth)
                    let wire = try item.encoded(options: .init(limits: .offline, isDeterministic: true))
                    phase("parse deterministic", opening: opening, depth: depth)
                    let again = try CBOR.parse(wire, options: .init(limits: .offline))
                    phase("equality", opening: opening, depth: depth)
                    guard item == again else { box.failure = "changed equality"; return }
                    phase("hash", opening: opening, depth: depth)
                    guard item.hashValue == again.hashValue else { box.failure = "changed hash"; return }
                    phase("description", opening: opening, depth: depth)
                    guard item.description == again.description else { box.failure = "changed description"; return }
                    phase("Codable encode", opening: opening, depth: depth)
                    let coded = try CBOR.Encoder(limits: .offline).encode(item)
                    phase("Codable decode", opening: opening, depth: depth)
                    let decoded = try CBOR.Decoder(limits: .offline).decode(CBOR.self, from: coded)
                    phase("Codable equality", opening: opening, depth: depth)
                    guard decoded == item else { box.failure = "coded"; return }
                    phase("cleanup", opening: opening, depth: depth)
                }
                // Every nested key comparison must resume in the same iterative
                // traversal even when the map entries are in opposite orders.
                var left: CBOR = 1, right: CBOR = 1, different: CBOR = 2
                for _ in 0..<128 {
                    left = .map(try CBORMap([.init(key: left, value: 0), .init(key: .null, value: 3)]))
                    right = .map(try CBORMap([.init(key: .null, value: 3), .init(key: right, value: 0)]))
                    different = .map(try CBORMap([.init(key: .null, value: 3), .init(key: different, value: 0)]))
                }
                guard left == right, left.hashValue == right.hashValue, left != different else {
                    box.failure = "reordered deep map keys"; return
                }
                // Arrays, maps with a text key and a tag that JSON may drop.
                for opening in [[0x81], [0xA1, 0x61, 0x61], [0xD9, 0xD9, 0xF7]] as [[UInt8]] {
                    let input = [UInt8]((0..<256).flatMap { _ in opening }) + [1]
                    phase("parse for JSON", opening: opening, depth: 256)
                    let item = try CBOR.parse(input, options: .init(limits: .offline))
                    phase("convert to JSON", opening: opening, depth: 256)
                    let json = try JSON(item, options: .init(limits: .offline))
                    phase("convert from JSON", opening: opening, depth: 256)
                    let again = try CBOR(json, options: .init(limits: .offline))
                    phase("JSON equality", opening: opening, depth: 256)
                    guard opening.count == 3 && opening[0] == 0xD9 ? again == 1 : again == item else { box.failure = "json"; return }
                    phase("cleanup JSON", opening: opening, depth: 256)
                }
            } catch { box.failure = "\(error)" }
        }
        thread.stackSize = 512 * 1024
        thread.start(); done.wait()
        #expect(box.failure == nil)
    }
}
