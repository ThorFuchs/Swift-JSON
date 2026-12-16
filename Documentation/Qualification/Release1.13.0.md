# 1.13.0 — Public content digest and Apple platform floors

Status: release candidate. Base: main commit `5c790f28dc143f6b8ec4f75283cbac017a94095d`
(tree `88d959e2f19d45968aa16c853073293adc45d4fb`, PR #144). This PR changes only the
version identity (`CLIReleaseVersion` 1.13.0, its CLI test expectation and the regenerated
CLI build identity), the dated changelog heading and this record. No merge, tag or
publication follows from preparation; the tag and GitHub release are the maintainer's
separate action after green CI on the exact merge commit.

## Contents

- **H01 public SHA-256** (admission `Documentation/Architecture/Release1.13/H01-PublicSHA256.md`,
  ratified 2026-12-13): `JSONSHA256` (bounded, streaming, `~Copyable`) and
  `JSONSHA256Digest` in `JSON`. One streaming SHA-256 core serves the public API,
  `JSONEnvelope`, schema builtins and example determinism; existing digests are
  byte-for-byte unchanged. The docs lane admits exactly the 11 symbols and 14
  relationships of `H01Additions.json` on top of the retained 1.12 graph.
- **Apple platform floors** (requested by Swift-Liquid 4.0, WP0): tvOS 18, watchOS 11 and
  visionOS 2 next to macOS 15 and iOS 18. Two availability checks gained the new
  platforms (`UTType.markdown` at the 27 releases, WebKit `WebPage` at visionOS 26).
- **JSONHTML preview model** (PR #148, admitted by the maintainer 2026-12-14, design note
  `Documentation/Architecture/PreviewModel.md`): `JSONHTMLPreviewModel` returns the
  structured layout's preview classification as public typed values for native viewers
  (first consumer: the JSONDocs app). Rendering output is unchanged. The docs lane admits
  exactly the symbols and relationships of `PreviewModelAdditions.json` before the H01 guard.
  JSONHTMLTests gain 4 root functions (111 native, 95 portable and WASI).

## Evidence on the base

All required checks of PR #144 passed on its final head `cddd613`: Native source
preflight, native, safety, docs, composition, archive-pr and platform-floor; Linux
source preflight, linux, linux-safety and composition on x86_64 and arm64.
`platform-floor` cross-compiled all 13 libraries and the floor consumer for the device
(watchOS arm64_32) and simulator of iOS, tvOS, watchOS and visionOS, and ran the
consumer on macOS in Debug and Release. That is compile-time evidence only; nothing
runs on those systems or on macOS/iOS below 27 in CI.

Test discovery: JSONTests 228 root functions (221 + 7 H01 tests); all other modules
unchanged against 1.12.1. Counts are pinned in `TestDiscovery.json`.

## Not in this release

JSONC (#140), the successor CLI roadmap (#137) and the macOS 14/iOS 17 floor (#80)
remain separate admissions. The Developer Kit and Developer Guide keep pinning the
published 1.12.1 until the post-release update after publication.
