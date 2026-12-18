# Release roadmap

Updated 16 December 2026. The latest published release is
[1.13.0](https://github.com/ThorFuchs/Swift-JSON/releases/tag/1.13.0).
`main` is the 2.0 line. Planning lives in GitHub milestones and issues; this page
gives the order and the reasons. The earlier roadmap (1.7 through the 1.12
programme and its gates) is kept at
[33a5f1d](https://github.com/ThorFuchs/Swift-JSON/blob/33a5f1d/Documentation/ReleaseRoadmap.md).

## Principles

- A minor release is additive. Anything that changes encoded output, adds cases to
  a public exhaustive enum or changes documented counters waits for a major. From
  2.0 on, failure codes, categories and domains are open structs (`JSONFailure.Code`,
  `JSONOperationDomain`, ...), so a minor release may add new codes.
- Features that build on the 2.0 API (CLI contracts, the Developer Kit) come after
  2.0.0, so they are pinned on the new behavior once.
- No root-package dependencies are added. Limits, failure categories and verdicts
  stay stable across the rebuild.
- Tags and publication remain deliberate maintainer actions under
  [RELEASING.md](../RELEASING.md).

## 2.0.0 — Foundation speed, Codable parity, JSONC

[Milestone 2.0.0](https://github.com/ThorFuchs/Swift-JSON/milestone/1).

| Work | Issue | Notes |
| --- | --- | --- |
| Performance rebuild W1–W7: buffer writer, numbers, direct Codable encoder and decoder, value model, modules, SWAR scanning | PR #156 and successors | Goal: parse, decode and encode at least as fast as Foundation on the comparative benchmarks. Statistics counters such as `workUnits` become implementation-defined. The deployment floor stays macOS 15 / iOS 18 / tvOS 18 / watchOS 11 / visionOS 2. |
| Codable parity with Foundation: `Decimal` and `URL` as numbers and strings, plain decimal notation for `Double`/`Float` | #165 | Built into the new encoder and decoder (W2–W4). Changes encoded output, so it belongs in the major. |
| Opt-in JSONC: comments and trailing commas | #140 | After W4, on the rebuilt lexer. New failure codes. Strict RFC 8259 stays the default. |
| CLI contract audit (CLI00) | #159 | Documentation only. Any CLI break it finds can still ship in 2.0. |

Pre-releases: `2.0.0-beta.1` after W4, when parse, decode and encode reach
Foundation level; `2.0.0` after W6. Fixes for 1.x go to a `release/1.x` branch
from the 1.13.0 tag, only on request.

## 2.1.0 — CLI and Developer Kit on the 2.0 API

[Milestone 2.1.0](https://github.com/ThorFuchs/Swift-JSON/milestone/2).

- CLI Developer Surface epic #137: CLI01 distribution and discoverability (#160)
  and CLI02 structural diff and patch commands (#161) first.
- Developer Kit for 2.0 (#157), successor of the unpublished kit 0.5.0.
- Merge patch generation (RFC 7396, #167), also as `swift-json diff --merge`.
- I-JSON profile (RFC 7493, #168).

## 2.2.0 — First binary format

[Milestone 2.2.0](https://github.com/ThorFuchs/Swift-JSON/milestone/3).

- `JSONCBOR` (#169): CBOR (RFC 8949) on the same value model, limits and errors,
  with exact bignums and decimal fractions, deterministic encoding, a defined
  CBOR/JSON mapping and Codable. Binary formats are products of this package
  (maintainer decision, 16 December 2026); MessagePack can follow on demand.

## Later

- CLI03 inspect (#162), CLI04 verified schema examples (#163), CLI05 agent and CI
  qualification (#164).
- Built-in RFC 3986 resolver for schema IDs (#158), after the module work.
- Foundation Models bridge (`feat/jf1-foundation-models-compatibility` spike):
  candidate for a separate package next to Swift-JSON.
- A macOS 14 / iOS 17 floor (#80, closed) only when a consumer needs it.

Watched, not planned: JSON Schema "v1" (the announced stable successor of
2020-12) once published, Draft-07 support if a consumer needs it, and the JSON
Structure Internet-Draft.

Out of scope: JSON5/HJSON, comment-preserving round trips, YAML/CSV/TOML engines,
JWT/JOSE, JSON-LD, BSON, Amazon Ion, JSON Type Definition, network schema
retrieval and LLM integration in the executable.
