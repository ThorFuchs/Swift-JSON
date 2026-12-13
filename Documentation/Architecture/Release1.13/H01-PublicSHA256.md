# H01 — Public SHA-256: architecture admission proposal

**Status: H01-A1–A7 RATIFIED BY MAINTAINER / IMPLEMENTED IN THE SAME PR /
RELEASE ADMISSION HOLD.** 2026-12-13, on `main` at `1b3202a` (1.12.1).
Proposed documentation-only first; the maintainer ratified it on 2026-12-13
and asked for implementation (section 7). No tag or publication follows.

## 1. Mission and scope

Expose the existing FIPS 180-4 SHA-256 implementation as a small, bounded,
streaming public API in the `JSON` product, so first-party consumers can drop
third-party cryptography packages that they use only for content digests.

First consumer: Swift-Content-Collections uses `swift-crypto` solely for its
generation identity (`ContentGeneration`). Removing it drops BoringSSL and
swift-asn1 from the graph and unblocks a WASI build. The maintainer chose
this option on 2026-12-13 over a private copy inside Content Collections.

Out of scope: other algorithms (SHA-1/384/512, BLAKE), HMAC, key derivation,
signatures, constant-time guarantees, CryptoKit/swift-crypto source
compatibility, a CLI subcommand, and any change to the envelope or JCS digests.

## 2. Source-bound findings

| Authority | Constraint |
|---|---|
| `Sources/JSON/Integrity/JSONSHA256Core.swift` | Package-private, one-shot over a `Collection`, returns 64 lowercase hex bytes, meters through `JSONHashAccounting`. Header states "No cryptography API is exported." |
| `Sources/JSON/Integrity/JSONHashMeter.swift` | `JSONWorkMeter` conformance: work in cancellation quanta, retained scratch, `inputBytes`. |
| `Sources/JSON/Codec/JSONEnvelope.swift`, `JSONSchemaBuiltins.swift`, `SchemaExampleDeterminism.swift` | The three existing callers; all one-shot, all expect the hex string. |
| `Scripts/public_check.py` lines 57–60 | The core file is mirrored byte-for-byte into `Tools/Qualification`; any change must update the mirror in the same commit. |
| `Sources/JSON/Errors/JSONResourceViolation.swift` | `JSONOperationDomain` is a public exhaustive enum; adding a case is source-breaking for exhaustive switches. |

## 3. Proposed public surface (H01-A1)

```swift
/// A 32-byte SHA-256 digest (FIPS 180-4).
public struct JSONSHA256Digest: Sendable, Hashable, CustomStringConvertible {
    public let bytes: [UInt8]                 // always 32
    public var hexadecimal: String { get }    // 64 lowercase hex characters
    public var description: String { get }    // "sha256:<hex>", the envelope spelling
    public init?(hexadecimal: String)         // exact 64 lowercase hex, optional "sha256:" prefix
}

/// Streaming, bounded SHA-256.
public struct JSONSHA256: ~Copyable {
    public init(limits: JSONLimits = .offline) throws
    public mutating func update<C: Collection>(_ bytes: C) throws where C.Element == UInt8
    public consuming func finalize() throws -> JSONSHA256Digest
    /// One-shot convenience.
    public static func digest<C: Collection>(_ bytes: C, limits: JSONLimits = .offline) throws
        -> JSONSHA256Digest where C.Element == UInt8
}
```

## 4. Decisions to ratify

- **H01-A1 Surface.** Exactly the two types above, in the `JSON` product. No
  protocol, no generic `HashFunction`, no `Codable` on the digest (callers
  choose their own spelling via `hexadecimal` or `description`).
- **H01-A2 Budgets.** The hasher owns one `JSONWorkMeter` for its lifetime, so
  work is cumulative across `update` calls and never resets. Input is charged
  against `inputBytes`, compression against `workUnits` in cancellation
  quanta, scratch against retained bytes. Exhaustion throws the existing
  `JSONFailure` resource violation. Cancellation is checked inside the loop.
- **H01-A3 Domain.** Use the existing `.core` domain, as `JSONEnvelope`
  reading already does. No new `JSONOperationDomain` case (would be
  source-breaking).
- **H01-A4 Noncopyable hasher.** `JSONSHA256` is `~Copyable` because it owns
  the noncopyable meter; copying a half-finished hash would also duplicate the
  budget. `finalize()` consumes it. The digest is an ordinary value type.
- **H01-A5 One core.** Refactor `JSONSHA256Core` into a streaming state
  (`absorb`, `finish`) used by both the public API and the three existing
  callers. The existing hex helper stays as a thin wrapper, so envelope and
  schema digests are byte-for-byte unchanged. The qualification mirror is
  updated in the same commit. Wrapping `&+` remains confined to the algorithm.
- **H01-A6 Claims.** Documentation says "content digest", never "secure",
  "authenticated" or "constant time". README feature table gains one row; the
  header line "No cryptography API is exported" is replaced by a pointer to
  H01.
- **H01-A7 Release.** Additive minor: ships as 1.13.0 under the normal gates.
  No tag or publication follows from passing tests alone.

## 5. Evidence required before merge of the implementation

- NIST CAVP SHA-256 ShortMsg and LongMsg byte vectors (pinned fixture with
  source URL and SHA), plus the 1,000,000 × "a" vector.
- Chunking: every split of messages of length 0…130 yields the one-shot digest
  (covers the 55/56/64-byte padding boundaries).
- Budget: input exactly at and one byte over `inputBytes`; work exhaustion
  mid-update; cancellation between quanta; cumulative charging across updates.
- Regression: existing envelope, schema-builtin and example-determinism
  digests unchanged (existing tests plus one new cross-check per caller).
- `public_check.py` passes (mirror identical); API baseline updated additively.
- Lanes: native (macOS), Linux, WASI.

## 6. Consumer migration (informative)

Content Collections replaces `SHA256()` / `update(data:)` / `finalize()` with
`JSONSHA256(limits:)` / `update(_:)` / `finalize().bytes` and removes
`swift-crypto` once 1.13.0 is published. Generation IDs stay identical because
both compute plain SHA-256 over the same framed bytes.

## 7. Ratification

| Item | Decision | By | Date |
|---|---|---|---|
| H01-A1–A7 | ratified, implement | Thorsten Fuchs (maintainer) | 2026-12-13 |
