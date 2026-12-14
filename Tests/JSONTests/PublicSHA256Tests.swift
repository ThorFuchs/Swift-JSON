// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import JSON

// Public-consumer tests for admission H01 (no @testable import).
@Suite("Public SHA-256")
struct PublicSHA256Tests {
    private struct DigestVectors: Decodable {
        struct Vector: Decodable { let length: Int; let sha256: String }
        let cases: [Vector]
    }

    @Test("NIST strings, the million-a vector and the pinned boundary fixture match")
    func knownAnswers() throws {
        for (text, expected) in [
            ("", "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"),
            ("abc", "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"),
            ("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq", "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"),
        ] {
            let digest = try JSONSHA256.digest(Array(text.utf8))
            #expect(digest.hexadecimal == expected)
            #expect(digest.bytes.count == 32)
            #expect(digest.description == "sha256:" + expected)
        }
        #expect(try JSONSHA256.digest(Array(repeating: UInt8(97), count: 1_000_000)).hexadecimal
            == "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0")

        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let fixture = try JSONDecoder().decode(DigestVectors.self, from: Data(contentsOf: root.appendingPathComponent("Fixtures/Integrity/SHA256Vectors.json")))
        #expect(fixture.cases.count == 24)
        for vector in fixture.cases {
            let bytes = (0..<vector.length).map { UInt8(truncatingIfNeeded: $0 * 37 + 11) }
            #expect(try JSONSHA256.digest(bytes).hexadecimal == vector.sha256)
        }
    }

    @Test("every two-part split of messages up to 130 bytes equals the one-shot digest")
    func splitsAreInvisible() throws {
        for length in 0...130 {
            let message = (0..<length).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ 7) }
            let whole = try JSONSHA256.digest(message)
            for split in 0...length {
                var hasher = try JSONSHA256()
                try hasher.update(message[..<split])
                try hasher.update(message[split...])
                #expect(try hasher.finalize() == whole)
            }
        }
        var bytewise = try JSONSHA256()
        for byte in "abc".utf8 { try bytewise.update(CollectionOfOne(byte)) }
        #expect(try bytewise.finalize().hexadecimal == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    @Test("hexadecimal parsing round-trips and rejects malformed text")
    func hexadecimalParsing() throws {
        let digest = try JSONSHA256.digest(Array("abc".utf8))
        #expect(JSONSHA256Digest(hexadecimal: digest.hexadecimal) == digest)
        #expect(JSONSHA256Digest(hexadecimal: digest.description) == digest)
        for bad in ["", "sha256:", String(digest.hexadecimal.dropLast()), digest.hexadecimal + "0",
                    digest.hexadecimal.uppercased(), " " + digest.hexadecimal.dropFirst(),
                    "SHA256:" + digest.hexadecimal, String(repeating: "g", count: 64)] {
            #expect(JSONSHA256Digest(hexadecimal: bad) == nil)
        }
    }

    @Test("input is charged cumulatively across updates, at and one byte over the limit")
    func cumulativeInputLimit() throws {
        var limits = JSONLimits.balanced
        limits[.inputBytes] = 100
        var exact = try JSONSHA256(limits: limits)
        try exact.update(Array(repeating: UInt8(1), count: 60))
        try exact.update(Array(repeating: UInt8(1), count: 40))
        #expect(try exact.finalize() == JSONSHA256.digest(Array(repeating: UInt8(1), count: 100)))

        var over = try JSONSHA256(limits: limits)
        try over.update(Array(repeating: UInt8(1), count: 60))
        let failure = try #require(throws: JSONFailure.self) { try over.update(Array(repeating: UInt8(1), count: 41)) }
        #expect(failure.resource?.metric == .inputBytes)
        #expect(failure.resource?.domain == .core)
    }

    @Test("work exhaustion and invalid limits throw JSONFailure")
    func workAndConfiguration() throws {
        var limits = JSONLimits.balanced
        limits[.workUnits] = 10_000
        var hasher = try JSONSHA256(limits: limits)
        let failure = try #require(throws: JSONFailure.self) { try hasher.update(Array(repeating: UInt8(0), count: 4096)) }
        #expect(failure.resource?.metric == .workUnits)

        var invalid = JSONLimits.balanced
        invalid[.cancellationQuantum] = 0
        #expect(throws: JSONFailure.self) { _ = try JSONSHA256(limits: invalid) }
    }

    @Test("a cancelled task stops hashing with CancellationError")
    func cancellation() async throws {
        let task = Task<Void, any Error> {
            while !Task.isCancelled { await Task.yield() }
            var hasher = try JSONSHA256()
            try hasher.update(Array(repeating: UInt8(0), count: 1 << 20))
            _ = try hasher.finalize()
        }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test("JSONEnvelope digests equal the public digest of the canonical payload")
    func envelopeCompatibility() throws {
        let payload = try JSONParser().parse(Data(#"{"b":[1,2.50,"x"],"a":true}"#.utf8))
        let encoding = try JSONEnvelope(type: "h01.test", version: 1, payload: payload).encode()
        let canonical = try JSONCanonicalWriter().write(payload)
        #expect(encoding.digest == (try JSONSHA256.digest(canonical)).description)
        #expect(JSONSHA256Digest(hexadecimal: encoding.digest) != nil)
    }
}
