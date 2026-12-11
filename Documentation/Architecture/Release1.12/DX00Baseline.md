# DX00 — exact release baseline and architecture inventory

**State: `EXACT_TAG_GRAPH_AND_MINIMAL_CONSUMERS_PASS / G0 INTEGRATION HOLD`** · 11 December 2026 · roadmap #133.

The preparation records below are historical where explicitly dated; the final R2 receipt consistency audit supersedes the earlier local-replay holds. #134 remains unmerged at this checkpoint.
This is the DX00 preparation return, not a 1.12 public-API admission, merged main baseline or full native qualification. The maintainer requested #134 integration and the complete DX00 wave. Do not fork 1.12 implementation from the pre-merge head, do not bypass CI, and do not republish 1.11.

## DX00.1 — source custody and integration

- Stable 1.11.0: published 2026-12-10 21:43:24 UTC; tag object `bbac8cc1ce0114b13b4f4ce3dcbab43527323875`, peeled commit `0ae4bd6cecc8760c93e21b956847abe547c75cd6`, tree `6f57b2b5885e6170228e6b2a72c2b83c2c68fcfc`. GitHub tag, commit and release metadata freshly checked; all five public asset metadata digests observed. No new download of all public release assets in this wave.
- R03 dispatch source `08dc6c561f22c7b66b9e0ca3b30704f6a9205b01` is confirmed by GitHub commit object to have that exact tree. R03 source manifest `0b13180ac2f0624be54fd482eb14eec262149f20e5fb3478a7f0b486d8eb8dea` (1,622 inputs).
- PR #134 head `eb4d0a101f480b1971972d66e1066124c58f8f39`, synthetic merge `686259cdae6004cf3216818f161fb2db1f660ad5`, both tree `b7b3621d7a4f2e88d09db4a26a557915e8c44185`. Base remains the published tag commit. PR source manifest `99daf049552f27fd1b7f8abb851d830aa468530c790f613dc8a3e5d8ab8fbd10` (1,625 inputs). All 1,625 archive files verified against docs and archive receipts; reconstructed Git tree matches exactly. 34 changed paths (31 replacements, 3 additions), no removal or Swift library/test/Package.swift byte change in #134.
- Actual main remains `0ae4bd6...` at observation. Native and Linux qualification still running, exact-tag Developer Kit gate passed. No unresolved review thread observed. Active ruleset #24848234 protects main with strict up-to-date Native aliases, PR and no bypass. Both canonical qualification gates remain required independently of the older ruleset configuration. No merge or new implementation branch was made in the preparation pass.
- When #134 qualifies, mark ready, protected expected-head squash merge, verify merged main tree equals `b7b3621d...` and observe Pages deployment separately. If base/head changes, re-audit instead of applying this delta blindly. Post-merge main/Pages identities are not yet observed.

## DX00.2 — compiler and API baseline

Independent offline audit of actual native-docs artifacts, both Apple Swift 6.4.2 (swiftlang-6.4.2.1.9 clang-2100.4.1.1), Xcode 27.2 (27B52), SDK 27.2, macOS 27.0.1 arm64:

| Population | R03 and PR #134 | Difference |
| --- | ---: | ---: |
| Compiler graph files | 19 | 0 |
| Catalog modules | 14 | 0 |
| Unique precise symbols | 2,369 | 0 |
| Relationships | 3,037 | 0 |
| Authored public declarations | 1,835 | 0 |
| Authored declaration source files | 130 | 0 hash differences |
| Curated DocC guide articles | 41 | 0 count delta |
| Executed README fences | 19 | 0 count delta |

All metadata, symbols, doc comments, source positions and relationships match after normalizing checkout-root URIs and ordering of the top-level symbol/relationship populations only. No symbol filters beyond the documented catalog set and authored declaration policy. Both DocC receipts record 1,835 documented declarations, no parameter-comment errors, zero DocC diagnostics in all 14 catalogs. Source ownership verified for each authored symbol. Normalized full graph SHA-256 `40bd1c032bd293c80c001b23c7cd6741687deb4fb12abffaa873b6910c387070`. 23/23 recorded docs log hashes verified for each artifact; archive outer and child command logs 6/6 verified plus child invocation and receipt hash. This is strong exact-tree-bound compiler evidence, not a fresh direct tag compilation. The exact-tag replay was mandatory per the plan and was subsequently completed by R2 (see final receipt audit below).

The local evidence bundle contains the complete 1,835-row CSV, normalized full compiler graph with 3,037 relationships, two full source maps, exact module and parameter/identity discovery contract, corpus manifests, guide inventory, machine-readable receipt, and executable offline verifier. Preserve the two original compiler ZIPs as authoritative inputs; do not treat the CSV alone as an API graph.

## DX00.3 — product, documentation, tests, and minimal consumers

| Product | Authored declarations | Primary tasks / existing authorities | Required direct consumer imports (prepared) |
| --- | ---: | --- | --- |
| JSON | 447 | strict parse/write, native Codable, exact numbers/scalars, scoped presence, Pointer, source map, JCS/envelope | JSON |
| JSONSchema | 192 | offline compiler/validator plans, Flag/Basic/Detailed | JSON, JSONSchema |
| JSONSchemaExamples | 60 | deterministic bounded independently certifiable examples | JSON, JSONSchema, JSONSchemaExamples |
| JSONStreaming | 92 | pull events/values, NDJSON, RFC 7464, located array, awaited writes; explicit EOF | JSON, JSONStreaming |
| JSONPatch | 28 | RFC 6902/7396, difference; staged and removed root != null | JSON, JSONPatch |
| JSONHTML | 277 | static/interactive render, diagnostics, difference, export | JSON, JSONHTML |
| JSONBridges | 5 | explicit checked native numeric conversion | JSON, JSONBridges |
| JSONNavigation | 56 | physical/virtual scope and coverage | JSON, JSONNavigation |
| JSONPath | 22 | RFC 9535, immutable plans, typed repeated occurrences | JSON, JSONPath |
| JSONInspection | 343 | shape, snapshots, projections, graph, immutable store and batch | JSON, JSONInspection |
| JSONTransform | 94 | bounded Transform VM, execution/selection and explicit completion | JSON, JSONTransform |
| JSONValueDSL | 27 | trusted authored values and checked finalization | JSON, JSONValueDSL |
| JSONSchemaDSL | 110 | trusted authored schema documents, checked finalization | JSON, JSONSchema, JSONSchemaDSL |
| JSONDSLCore | 82 | shared generic DSL support, not a standalone product | n/a |
| swift-json | n/a | private JSONCLIEngine; existing `query` is Transform, not RFC 9535 | separate CLI qualification |

All products have existing authored DocC entry points. Use a central task chooser, not optional-product re-exports. See `product-ownership.csv` for direct/private dependencies, boundary conditions and guide counts. Keep JSONRegexRuntime, JSONFilterRuntime and JSONCLIEngine private. Manifest has 13 libraries, 1 executable, 0 root dependencies, Swift tools/compiler 6.4+, language 6, macOS 15/iOS 18 deployment; Apple qualification on macOS/SDK 27+, Linux ARM64/x86_64, WASI separately scoped. Current lower Apple runtime support issue is not part of this release.

TestDiscovery.json copied byte-equivalently in content from source, source SHA-256 bound to tag receipt, maps: Native 1,184, Linux 1,168 per architecture, WASI 1,080; parameters 408 Native/Linux, 371 WASI; shared-state 74 Native/73 portable. Identity lists include 10 prepared entry, 12 store, 32 workflow, 9 structural acceptance, 43 integration, 59 transform identities (overlap across lists expected, not summed). 49 finite core cap outcomes; existing Python qualification harness 41 and event receipt harness 19, preserved. Existing pinned syntax 318 cases (101 accepted, 186 rejected, 31 policy), schema 2,337 (2,300 evaluated, 37 policy exclusions), and JSONPath CTS 753 (270 invalid selectors, 483 evaluation). Independently checked CTS manifest and all four fixture hashes/sizes plus actual case count. No new conformance execution claimed. Original 1.11 qualification and controlled-performance exception remain release-specific. 10% median/retention review trigger unchanged; no 1.12 performance pass.

New external package `MinimalConsumers` uses exact public URL/tag and 13 independent executable targets, one optional product task per target, with only relevant imports/dependencies. Each has a real semantic assertion and exact completion marker; 26 Debug/Release markers required. All 14 Swift files (including manifest) passed parser-only local checks using Swift 6.2.1. This is **not** typechecking or execution. The original #134 exact-tag kit passed 125 checks in each configuration and all imports; it is not these independent minimal-consumer builds. Fresh replay script guards actual tag object, commit, tree, all tracked file hashes, package inventory, matching compiler and complete graph, external resolved pin, both builds, all 26 exact markers and checkout integrity. Unsupported-host negative control fails closed. It makes no GitHub writes. Execute on a supported matching Mac host and review the returned receipt before G0.

## DX00.4 — housekeeping and release boundaries

- `AGENTS.md` current facts corrected in a local staged delta: stable 1.11.0, publication record, #133 roadmap, released JSONPath/Inspection surface, full published Transform surface (historical 42 are only a subset). Historical qualification files remain untouched.
- `Package.swift` stale candidate comments corrected. Its bytes participate in CLI source identity; official generator regenerated `Sources/JSONCLIEngine/CLIBuildIdentity.swift` (no public library code or manifest semantic change, no CLI version change). `git apply --check`, identity `--check` and public_check from the patched Git-free archive passed (1,625 files, 49 finite metrics, 3 profiles; no reachable-history validation on archive). Reversed patch after checking. New development branch must independently qualify the regenerated identity; no effect on immutable 1.11 tag/assets.
- #133 remains leading issue. #105 is unpublished Developer Kit 0.3.0 predecessor; #134 kit 0.4.0 succeeded in exact-tag recipe qualification; external manifest-schema check, host install/discovery, independent agent trials and separate kit publication are still open. Keep #105 open or explicitly link a successor, do not imply publication. #80 (macOS14/iOS17 and URI resolver) is separate scope and not admitted. #104, #110, #122 and #128 were previously closed; preserve donor heads and distinguish ancestry from supersession. No blanket closure or tag mutation.
- Downstream Swift-MCP-SDK can bind to released 1.11's constructed integer behavior. No downstream repo was modified or new downstream requirement inferred.

## DX00.5 — design register

`DesignRegister.json` / `.csv`: 11 proposed B entry points with signatures derived from current authoritative operations, defaults, source SHA-256, one-meter contract, failure semantics, overload checks and required evidence. Additional 3 optional B and 5 C entries recorded separately; 19 decision rows in all. All `DESIGN_CANDIDATE_NOT_ADMITTED`, no implementation branch/commit or qualification evidence asserted for any new API. B01 source-specific copy paths, B02 String result accounting, B03 raw schema admission and Detailed selection, B04 plan re-admission, B05 removed-root semantics have separate authority records. C1–C5 require independent architecture decisions. No new API implemented here.

## G0 closure criteria and precise status

| Gate | State |
| --- | --- |
| P0: #134 protected merge and merged-main tree | HOLD, pending canonical CI and protected merge |
| P0: stable Pages identity | NOT OBSERVED, follows actual main run |
| DX00.2: R03/tag tree and PR compiler graph equivalence | PASS_OFFLINE_SOURCE_AND_COMPILER_GRAPH_EQUIVALENCE_ONLY |
| DX00.2: new exact-tag compiler run | PASS on supported operator host; R2 receipt independently checked for consistency |
| DX00.3: product, source, test, corpus and guide inventory | PREPARED and offline verified within scope |
| DX00.3: new minimal-import consumers | PASS, 26/26 exact markers; 13/13 Debug/Release marker output parity |
| DX00.4: local hygiene delta | PREPARED; patch/identity/public_check PASS; no GitHub commit |
| DX00.5: design register | PREPARED, 19 rows; none admitted |
| G0 | HOLD only for remaining integration/main/Pages and candidate qualification; no G1/new public source code yet |

## Evidence links

- [Release 1.11.0](https://github.com/ThorFuchs/Swift-JSON/releases/tag/1.11.0); [#132 admission and prior surface review](https://github.com/ThorFuchs/Swift-JSON/pull/132); [#133 roadmap](https://github.com/ThorFuchs/Swift-JSON/issues/133); [#134 post-release](https://github.com/ThorFuchs/Swift-JSON/pull/134).
- [R03 dispatch native-docs artifact 16452321378](https://github.com/ThorFuchs/Swift-JSON/actions/runs/48636282342/artifacts/16452321378); [PR134 native-docs 16460344147](https://github.com/ThorFuchs/Swift-JSON/actions/runs/48658522936/artifacts/16460344147); [PR134 native-archive-pr 16460988746](https://github.com/ThorFuchs/Swift-JSON/actions/runs/48658522936/artifacts/16460988746). Scoped archive is not full release reproduction.
- [Native CI](https://github.com/ThorFuchs/Swift-JSON/actions/runs/48658522936); [Linux CI](https://github.com/ThorFuchs/Swift-JSON/actions/runs/48658523028); [exact tag kit CI](https://github.com/ThorFuchs/Swift-JSON/actions/runs/48658523050). No publication of 1.12 or kit performed.


## DX00-R1 — 11 December 2026: operator graph pass, streaming fixture recovery

The operator supplied the fresh exact-tag receipt from Apple Swift 6.4.2 / Xcode 27.2 / macOS 27.3 ARM64. Tag and external consumer checkout each verified all 1,622 tracked source hashes; exact-tag graph extraction and full graph comparison passed (19 files, 2,369 symbols, 3,037 relationships, normalized SHA-256 `40bd1c032bd293c80c001b23c7cd6741687deb4fb12abffaa873b6910c387070`). The public SwiftPM pin is exact 1.11.0 at `0ae4bd6cecc8760c93e21b956847abe547c75cd6`. The operator receipt has 24 successful commands, then one failed Debug build; zero consumer runtime markers. The original raw run is operator-held. No full consumer pass is claimed.

Observed compiler diagnostics at the two `next()` calls in the new DXJSONStreaming fixture: actor-isolated top-level mutable iterator cannot call a mutating async method. R1 moves that iterator and its collected values into one invocation-local async throwing function. Both pulls, the exact values `[1, .null]`, nil at terminal EOF, the same input/chunking and the same marker are preserved. No library source, package pin, public API, safety setting or qualification expectation changes. A supplemental Swift 6.2.1 Linux signature/ownership stub reproduces the original compile refusal and accepts the corrected fixture under complete strict concurrency; this is not Swift 6.4.2 product qualification. All 14 fixture Swift files parse; the fresh exact-tag replay still requires 26 actual Debug/Release markers. The R1 replay additionally records the fixture revision and verifies all 14 consumer source hashes before and after execution.

G0 remains HOLD: #134 protected integration and Pages, R1 consumer build/runtime, and DX00 integration remain outstanding. Historical evidence and the library tag remain immutable.

## DX00-R2 — fixture materialization recovery (11 December 2026)

R1 operator output reports all package SHA-256 checks OK, followed by a HOLD at `validate_fixture(consumer)` immediately after `shutil.copytree`. Original fixture validation succeeded by control flow; no R1 consumer build ran. The differing paths/bytes were not printed, so the exact cause is unresolved (metadata transfer, including possible AppleDouble files on T7, is a hypothesis). The R0 exact-tag graph PASS remains separate evidence.

R2 preserves all fourteen manifest/consumer Swift files, all R1 semantic assertions and the exact tag/graph/26-marker contract. Instead of copying a directory with metadata, it creates exactly the expected fourteen files using exclusive binary writes. It verifies the complete directory and file inventory and every expected SHA-256 immediately on the destination before the expensive tag replay. Missing, changed, unexpected and invalid paths are recorded in the receipt, with extra-file header/hash and AppleDouble-magic diagnostics. No hidden or extra source is admitted; only named SwiftPM-generated root outputs are excluded from later source-only checks. The original source check and post-resolve, pre-build and post-run checks remain mandatory. No change to library source, pin, tag, or repository delta. The R1 run remains untouched. At R2 preparation, supported-host replay was NOT RUN; superseded by the successful operator return below.


## DX00-R2 — final operator receipt review (11 December 2026)

The operator completed the R2 replay on Apple Swift 6.4.2 (swiftlang-6.4.2.1.9 clang-2100.4.1.1), Xcode 27.2 build 27B48, SDK 27.2 and macOS 27.3 ARM64. The terminal return recorded 59/59 distribution manifest checks and 12/12 fixture integrity tests, followed by 26/26 exact-version executable witnesses. The subsequent complete pasted receipt was parsed against the actual R2 harness, local source map and graph. The original raw receipt bytes and command logs remain operator-held; this is a consistency audit of the reported values, not an independent rerun or verification of all raw log preimages.

- 56/56 unique commands in the expected order completed with exit 0. All 112 log-digest fields well formed. Independently reconstructed 26 expected marker stdout hashes, 26 empty stderr hashes and 13 equal Debug/Release marker pairs. Both builds succeeded.
- All four checkout populations are exactly 1,622 tracked files; reconstructed Git commit/tree/tag and tracked-name output digests match, all clean-check stdout digests empty. Single public HTTPS SwiftPM pin exact 1.11.0 at `0ae4bd6cecc8760c93e21b956847abe547c75cd6`.
- Fresh exact-tag compiler graph: 19 files, 2,369 symbols, 3,037 relationships; normalized digest `40bd1c032bd293c80c001b23c7cd6741687deb4fb12abffaa873b6910c387070` equals the original audited baseline.
- Seven fixture integrity checkpoints exactly match the locally verified 14-file source map; digest `b0728bd3942843b0c828d96e842e49b8c886302fe8ebe92b0f09e153389ddece`, no missing, changed, unexpected or invalid entries.
- Reported final status `PASS_EXACT_TAG_GRAPH_AND_MINIMAL_CONSUMERS`. Sanitized [reviewer receipt audit](DX00R2ReceiptAudit.json), SHA-256 `498d6bafd290f9163959ba9aae28c26989fd27270e7ec84b5eb21ef7d14a8d23`. See [operator return](https://github.com/ThorFuchs/Swift-JSON/issues/133#issuecomment-7604155024) and [receipt audit](https://github.com/ThorFuchs/Swift-JSON/issues/133#issuecomment-7604228915).

At this preparation checkpoint #134 Native and Developer Kit workflows have succeeded; Linux attempt 2 x86_64 is running. G0 stays HOLD until both canonical gates, protected merge, exact resulting main tree, stable Pages identity and DX00 delta qualification/integration are verified. No performance exception is inherited and no individual new API is admitted.
