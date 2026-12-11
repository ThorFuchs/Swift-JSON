# DX-A01–A06 — Developer Learnability Power Wave R0

**Status: implementation prepared; native qualification and integration pending.**

DX-A is additive documentation and executable public examples, not a public API
admission. It follows the DX00 exact-tag baseline and the roadmap in #133. The
preparation input is the independently verified PR #134 archive, head
`eb4d0a101f480b1971972d66e1066124c58f8f39`, tree
`b7b3621d7a4f2e88d09db4a26a557915e8c44185`. The separate seven-file DX00 R2 delta
is the first integration layer. The wave must not be integrated before the
parent is protected-merged and that main tree is confirmed. No new release tag.

## Delivery

| Sprint | Source deliverable | Acceptance on the successor |
| --- | --- | --- |
| A01 | Central task chooser, 24 tasks in Everyday (9), Control (11), Expert (4) | Complete unique inventory, actual dependencies and public routes |
| A02 | Core parsing/writing, Codable, Pointer/scalar identity, Navigation, RFC 9535 JSONPath, distinct Transform | Exact task markers and preserved failure/coverage semantics |
| A03 | Schema plan, Basic/Detailed, certified example, Patch, NDJSON, RFC 7464, root array completion | Both validation dispositions, real framing/completion and explicit resource limits |
| A04 | Inspection batch, shape, snapshot/projection, graph, immutable store; interactive and static HTML, Bridges and DSLs | Source/owner, checked conversion, rendering and certification boundaries |
| A05 | Correct obsolete E2 and indexed presence wording, HTML defaults, diagnostic scope and 15 literal Throws omissions | Compiler-derived comment coverage; unchanged semantic graph |
| A06 | 24 separate executable targets, 13 directly curated new DocC articles, developer portal route, fail-closed docs qualification | All 48 runtime witnesses, 50 commands, 14 catalogs, existing 41 plus 13 new guide articles, all previous gates |

`Documentation/DeveloperGuide/Tasks.json` and the executable files under
`Examples/DeveloperGuide/Sources` are the authoritative inputs. The central
Markdown guide, product-specific articles and SwiftPM manifest are generated;
`Scripts/developer_guide.py --write` explicitly regenerates them. Ordinary checks
are read-only. Each example is an independent executable target with only its
listed imports and product dependencies, using the current candidate package
as a path dependency. Installation guidance for users pins published 1.11.0.
Do not confuse candidate execution with DX00's separate exact-tag qualification.

The site generator creates `/Swift-JSON/developer/` and links to the product
articles. Existing README fences (19), schema-example examples (10) and the
schema-example consumer remain intact. The new certified-example fence in
`DeveloperTasks.md` is explicitly delegated to the new source-binding and
runtime guard rather than counted in the historical schema-example generator.

## Invariants

- 13 libraries, CLI, 14 DocC catalogs, existing product/target dependencies;
  no public declaration additions, removals or signature changes intended.
- 11 production Swift files have documentation-comment-only edits. The generated
  CLI build identity changes as required by its existing source-input contract;
  the identity is generated, not an engine behavior change.
- Existing Tests bytes, test discovery contract, resource profiles, and limits
  matrix are identical to the #134 archive. All 49 finite metrics and three
  resource profiles remain. Native/Linux/WASI gates are not weakened.
- Semantic compiler-graph guard compares all graph data except doc comments,
  declaration positions, compiler generator spelling and normalized source-root
  URIs; source file, availability, signatures and relationships are retained.
  The expected baseline is 19 graph files, 2,369 precise symbols, 3,037
  relationships and 1,835 authored public declarations. These are existing
  baseline values, not newly executed candidate compiler results.
- The DX-A guard must not be silently loosened for DX-B; admitted additive API
  changes require an explicit reviewed successor comparison policy.

## Preparation evidence (not native admission)

- Source-binding and graph/route/harness regression tests: 26/26, including
  simulated runner cases (not real product execution).
- Existing site regression tests: 24/24; qualification harness: 41/41;
  event-receipt harness: 19/19.
- Parser-only Swift 6.2.1 Linux checks: 38/38; no Swift 6.4 typecheck/runtime claim.
- Historical schema-example source check: 10/10; existing 19 README fences
  match their compiled consumer source. Offline graph baseline check passed
  against the already qualified DX00 original graph.
- Native guide preflight rejects the unsupported local Linux host before any
  product build. Candidate Debug/Release, fresh compiler graph, DocC conversion
  and generated site qualification are **NOT RUN** on a supported native host.
- The public distribution and generated CLI identity are locally checked in a
  Git-free archive. Full tracked/history checks are required on the real branch.

## Exit gate

Require protected #134 admission, exact main identity, separate DX00 and DX-A
commits, candidate qualification on supported hosts and independently verified
receipts. The native docs lane must run the full old suite plus the new guide
suite and graph guard, compile and run all 24 targets in both configurations,
verify exact stdout markers and parity, build all catalogs with no warnings,
curate the articles, and build/check the portal routes. Preserve raw logs and
exact source identities. No new performance or compatibility claim follows from
source-level checks. No change to release tag/assets or production engine APIs.
