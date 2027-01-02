# Release roadmap

Updated 2 January 2027. The latest published release is
[2.3.0](https://github.com/ThorFuchs/Swift-JSON/releases/tag/2.3.0)
([release notes](ReleaseNotes/2.3.0.md)); 1.x continues on `release/1.x` (1.14.0).
`main` is the 2.x line. Planning lives in GitHub milestones and issues; this page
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

## 2.0.0 — Foundation speed, a Swift-native API, JSONC

[Milestone 2.0.0](https://github.com/ThorFuchs/Swift-JSON/milestone/1). What changes for
clients is in the [migration guide](Migration/2.0.md).

Done on `main`:

| Work | Issues | Notes |
| --- | --- | --- |
| Performance rebuild W1–W5 and first W6/W7 steps: buffer parser and writer, numbers, Codable encoder and decoder, value model, work meter, module performance, SWAR scans | #156, #205, #208, #210 | Statistics counters such as `workUnits` are implementation-defined. The deployment floor stays macOS 15 / iOS 18 / tvOS 18 / watchOS 11 / visionOS 2. |
| Codable parity with Foundation: `Decimal`, `URL`, plain decimal number spelling | #165 | Changes encoded output. |
| Opt-in JSONC | #140 | Strict RFC 8259 stays the default. |
| Direct model coding (`JSONReader`, `JSONEmitter`, `@JSONCodable` in Swift-JSON-Macros) | #195, #199 | |
| API wave: open failure codes, typed throws, one method per operation, value ergonomics, Foundation-style coders, byte I/O, async sequences, typed DSLs, product cleanup | #180 (#170–#178) | |
| Foundation Models bridge, product `JSONFoundationModels` | #179 (#206) | |

2.0.0-beta.1 freezes the public API. Before the tag (#200): the public API baseline
(`Documentation/Architecture/PublicAPI.txt`, checked by the docs lane), a complete
migration guide, README and CHANGELOG. The release preparation sets the CLI
version to `2.0.0-beta.1` and adds the [release notes](ReleaseNotes/2.0.0-beta.1.md);
the GitHub release was a prerelease (tagged 20 December 2026).
2.0.0 follows with the same API: the release preparation sets the CLI version to
`2.0.0` and adds the [release notes](ReleaseNotes/2.0.0.md). Tag and release are
maintainer actions.

Before 2.0.0 the macro parity work and the `#json` / `#jsonPath` macros landed in
Swift-JSON-Macros, together with W6 module performance (#201) and W7 SWAR
scanning (#202).

Fixes for 1.x go to the `release/1.x` branch, only on request. Swift-JSON-Vapor
(#12), Swift-JSON-Hummingbird and Swift-JSON-Macros adopted 2.0 at the beta tag.

## 2.1.0 — Command line and changes

[Milestone 2.1.0](https://github.com/ThorFuchs/Swift-JSON/milestone/2), done on `main` in this order
([release notes](ReleaseNotes/2.1.0.md)):

1. CLI commands as a public library, product `JSONCommands` (#182); the executable
   becomes a thin wrapper. Later commands are added to this library.
2. Merge patch generation (RFC 7396, #167) and ID-based array matching for
   `JSONPatch.difference` (#204), with the `swift-json diff` command.
3. The remaining diff and patch commands (CLI02, #161): `diff --check` and
   `patch --merge`.
4. `inspect shape` and `inspect structure` (CLI03, #162).
5. `--number-style` for `jsonpath` and `stream` (#203) and the I-JSON profile
   (RFC 7493, #168).
6. CLI distribution and discoverability (CLI01, #160): `capabilities`, shell
   completions and prebuilt programs for macOS and Linux.

The Developer Kit for 2.x (#157) is a separate release. Kit 0.6.0 targets Swift-JSON 2.2.0
and Swift-JSON-Macros 2.1.0; see [the kit page](AgentDeveloperKit.md).

## 2.2.0 — Schema and models

[Milestone 2.2.0](https://github.com/ThorFuchs/Swift-JSON/milestone/3), done on `main` in this order
([release notes](ReleaseNotes/2.2.0.md)):

1. Infer a JSON Schema from data (#183): `JSONSchemaInference` and `swift-json schema infer`.
2. Generate Swift types from data or a schema, product `JSONCodeGen` with
   `swift-json types` (#184). TypeScript may follow.
3. `@JSONSchema` macro in Swift-JSON-Macros, released there separately.
4. Verified schema examples: `swift-json schema example` (CLI04, #163).
5. Provider schema profiles for Anthropic, Gemini and MCP tools (#230).
6. Built-in RFC 3986 resolver for schema IDs (#158), adopted after a comparison with
   Foundation. Faster schema compilation (PR #252) and opt-in behavior of earlier drafts
   (PR #250) came in as well.
7. Agent and CI qualification (CLI05, #164), which closes the CLI epic (#137).

## 2.3.0 — First binary format

[Milestone 2.3.0](https://github.com/ThorFuchs/Swift-JSON/milestone/4), done on `main`
([release notes](ReleaseNotes/2.3.0.md)):

- `JSONCBOR` (#169): CBOR (RFC 8949) on the same limits and errors, with exact
  bignums and decimal fractions, deterministic encoding, a defined CBOR/JSON mapping,
  Codable and `swift-json cbor`. The value is a type of its own close to the wire format
  ([ADR 0026](Decisions/0026-cbor.md)). Binary formats are products of this package
  (maintainer decision, 16 December 2026); MessagePack can follow on demand.
- Official meta-schemas as a caller's resource, meta-schemas compiled into the library
  ([ADR 0025](Decisions/0025-embedded-meta-schemas.md)) and faster cold compiles.
- `JSONStrictSchema`, the rewrite for services that demand every property
  ([ADR 0027](Decisions/0027-strict-schemas.md)), and tests of `JSONFoundationModels` with
  Apple's own types.

## Later

- `RawSpan` input and output, once the deployment floor allows Span API.
- A macOS 14 / iOS 17 floor (#80, closed) only when a consumer needs it.

Watched, not planned: JSON Schema "v1" (the announced stable successor of
2020-12) once published, Draft-07 support if a consumer needs it, and the JSON
Structure Internet-Draft.

Out of scope: JSON5/HJSON, comment-preserving round trips, YAML/CSV/TOML engines,
JWT/JOSE, JSON-LD, BSON, Amazon Ion, JSON Type Definition, network schema
retrieval and LLM integration in the executable.
