# Execution checkpoint — 11 December 2026

DX00-R2 completed the fresh exact-tag graph and 26/26 external minimal-consumer runtime witnesses. See [DX00 baseline and closure evidence](DX00Baseline.md) and [reported receipt consistency audit](DX00R2ReceiptAudit.json). This closes the local replay requirement but not G0. The remaining P0/G0 gates and all new-API admission rules in this plan remain mandatory.

# Swift-JSON 1.12.0 — Developer Experience & API Consolidation

**Control Tower III · 10 December 2026 · execution-plan proposal R0**

Status: roadmap direction approved by the maintainer; detailed scope, signatures and implementation gates below are proposed for review. No individual new API, release candidate, controlled-performance exception or publication is admitted by this document. The plan is prepared while post-release PR #134 is still under qualification. It must be rebound to the actual protected-main commit/tree before source implementation.

## 1. Executive outcome

Make the existing Swift-JSON family significantly easier to discover, compose and use correctly without simplifying away its exactness, boundedness or product boundaries. Version 1.12.0 is a **minor, additive release**, not a new engine or a compatibility-breaking 2.0.

A developer should be able to find the right product, copy a minimal working example, select the appropriate convenience or expert operation, obtain a report when useful, and understand limits and failures without first learning internal machinery. Existing advanced consumers retain their public surface and semantics.

### Recommended scope envelope (not yet individual API admission)

- **Committed planning core:** DX00 baseline; DX-A learnability and guide correction; DX-B design and qualification of the eleven previously identified additive API candidates. Every candidate must be explicitly admitted, revised or rejected, with a reason; no speculative signature is promised by roadmap approval alone.
- **Cross-product priorities:** DX-C1 typed locations and DX-C2 structured diagnostics first, since they connect established query, navigation, validation and source-attachment workflows. Admit only exact, bounded designs with demonstrated consumer need.
- **Conditional scope:** DX-C3 complete bounded collection, DX-C4 rendering presets and DX-C5 a distinct RFC 9535 CLI command. Review each and select independently; defer an unsafe or disproportionate increment instead of relaxing its contract. Adjacent Codable/report conveniences, labelled integer factory and report mapping also require their own admission.
- **Explicitly outside this train unless separately authorized:** changing Apple deployment floors (#80), adding a root dependency or new umbrella engine, persistence/database/indexes, implicit lossy conversions, silent policy changes, broad enum growth, breaking removals, new unrelated query grammars, rewriting published tags/assets, making the 2.0 compatibility promise prematurely.

## 2. Baseline and authority

Repository: [ThorFuchs/Swift-JSON](https://github.com/ThorFuchs/Swift-JSON). Roadmap owner issue: [#133](https://github.com/ThorFuchs/Swift-JSON/issues/133). Original approved design backlog: commit `fcd38a111615b2f06cc105a05310280c195d7238`, [DeveloperExperience.md](https://github.com/ThorFuchs/Swift-JSON/blob/fcd38a111615b2f06cc105a05310280c195d7238/Documentation/Architecture/Release1.12/DeveloperExperience.md). Review checkpoint: [#132 developer-surface review](https://github.com/ThorFuchs/Swift-JSON/pull/132#issuecomment-7594954107).

| Authority | Recorded identity / observation |
|---|---|
| Published library | [1.11.0](https://github.com/ThorFuchs/Swift-JSON/releases/tag/1.11.0), published 2026-12-10 21:43:24 UTC |
| Annotated tag object | `bbac8cc1ce0114b13b4f4ce3dcbab43527323875` |
| Published commit | `0ae4bd6cecc8760c93e21b956847abe547c75cd6` |
| Published tree | `6f57b2b5885e6170228e6b2a72c2b83c2c68fcfc` |
| R03 candidate | `08dc6c561f22c7b66b9e0ca3b30704f6a9205b01`, identical tree after #132 protected squash merge |
| Post-release PR | [#134](https://github.com/ThorFuchs/Swift-JSON/pull/134), head `eb4d0a101f480b1971972d66e1066124c58f8f39`, draft at initial inspection |
| Products | 13 libraries, 1 CLI; JSONDSLCore is shared support, not a standalone product |
| Public graph review | 1,835 authored declarations, 2,369 graph symbols, 130 unchanged declaration-source files, 14 DocC catalogs; fresh exact-tag graph passed in DX00-R2 |
| Package | Swift tools/compiler 6.4+, Swift language mode 6; macOS 15 / iOS 18 deployment; root dependencies empty |
| Historical full-root expectation | macOS 1,184 / Linux 1,168 per architecture / WASI 1,080 functions; 408 native/Linux and 371 WASI parameter invocations; 74 native / 73 portable shared-state functions |
| Historical additional guards | 49 core cap outcomes; Python qualification harness 41 tests; event receipt harness 19; pinned independent suites and historical maintenance identities |
| Release evidence | Native/Linux/full archive: 30 successful jobs plus 2 intended publish skips; full archive child 63/63 commands; operator WASI 87/87 commands, 40/40 module integrity checks |
| Performance | 1.11-specific explicit exception only; no measured pass or speed/throughput/RSS claim |

The discovery counts are historical source-bound expectations, not precomputed 1.12 acceptance totals. Derive and review exact identity deltas for each admitted increment. Treat synthetic merge commit, PR head, actual main and published tag as distinct identities; compare exact trees/manifests where appropriate. Preserve original evidence.

## 3. Execution model and gates

Proposed branch convention: `work/1.12-dx-00-baseline`, `work/1.12-dx-a-*`, `work/1.12-dx-b-*`, `work/1.12-dx-c-*`, then `work/1.12-release-candidate`. Main is sole integration authority. Do not fork from a stale 1.11 development candidate or the old roadmap branch. Use small independent PRs where possible; stack only dependencies that are real, qualify the actual integration tree, and avoid launching redundant full matrices merely to record planning documents. Branch names are proposals; inspect existing branches before creation.

Each wave follows **design → admission → RED/contract controls → implementation → focused evidence → protected integration**. A design-only pass is not implementation qualification. Normal PR qualification includes both canonical Native/Linux gates, required legacy aliases if still protected, scope-appropriate archive, and exact artifact/receipt validation. Final release requires independent full archive and WASI in addition. Fail closed on missing/cancelled/stale evidence. No automatic publication.

| Gate | Decision / exit requirement |
|---|---|
| P0 | Post-release #134 integrated through normal protections after exact-head checks; verify actual main and Pages publication separately. Record remaining kit gates without implying publication. |
| G0 | Immutable baseline receipt, complete compiler graph, declaration/source map, exact tests and docs inventory; discrepancies resolved or explicitly scoped. |
| G1 | Human review of semantic contracts and proposed public signatures, including defaults, ownership, failure precedence, availability, overload and budget mapping. |
| G2 | Focused actual implementation evidence with public consumers, compiler negatives, parity, resource and cancellation controls. |
| G3 | Both Native/Linux canonical gates and protected checks on the actual integration source; docs and archive-pr witnesses; no weakened inventory. |
| G4 | Controlled matched performance qualification on supported idle host with reviewed thresholds, or separately authorized exact-release disposition. No inherited exception. |
| G5 | Exact release candidate: full Native/Linux/WASI/strict safety/DocC, independent Git-free full native replay, final API and source/archive evidence. |
| G6 | Maintainer release authorization, protected integration and exact tree reconciliation; immutable tag/draft/assets verified before publication; post-release exact-tag verification. |

## 4. DX00 — release baseline and architecture inventory

| Work package | Deliverable / evidence |
|---|---|
| DX00.1 | Resolve #134, verify merged main tree, stable site build identity; distinguish published 1.11 tag from current development main. Historical #104/#110/#122/#128 are closed; do not silently infer ancestry for closed alternatives. |
| DX00.2 | Capture exact 1.11 tag graph from real Swift 6.4+ compiler, compare to prior source-bound graph; normalize only reviewed non-semantic metadata; preserve overloads, availability, attributes, generics, conformances and public callable identities. |
| DX00.3 | Map each of 13 products and CLI to public tasks, authoritative APIs, optional imports and private boundaries. Capture minimal external consumer, exact discovery and corpus baseline, platform matrix, current guide coverage and known performance holds. |
| DX00.4 | Review stale contributor and package comments (`AGENTS.md` still describes 1.10 as latest and JSONPath admission as held at #134 head); correct current claims without editing historical evidence. Audit open issues #133/#105/#80, release asset custody and downstream needs. |
| DX00.5 | Design register: one row per candidate with owner, authority call, exact signature/defaults, resource ledger, errors, compatibility, evidence IDs, decision and branch/commit. Freeze G0 before public code. |

Exit: baseline reproducible and reviewed, no 1.12 API yet. Exact tag and main receipt links recorded in the architecture programme.

## 5. DX-A — Developer Learnability (no public signature changes)

Progressive disclosure is presentation and workflow design, not access-level reduction.

| Sprint | Scope | Acceptance |
|---|---|---|
| A01 | Central task chooser, product/import map, Everyday / Control / Expert navigation | Correct links and product names; representative tasks independently discoverable; no umbrella/re-export |
| A02 | Core exact values, strict parse/write, Codable, presence/scoped reads, Pointer, Navigation, JSONPath versus Transform | Executed minimal-import examples; exact scalar/number/presence semantics; failures and options explicit |
| A03 | Schema plan/validation, Basic/Detailed diagnostics, certified examples, Patch root-removal distinction, framed streaming including RFC 7464 | Compiled and executed examples; invalid verdict versus operation failure; EOF/completion and frame chooser |
| A04 | Inspection shape/snapshots/projections/graphs/stores and JSONHTML intent/policies; Bridges and both DSLs | Source ownership/provenance/coverage and platform scope explicit; report-first workflows preserved |
| A05 | Correct obsolete E2 QuickEntryPoints text, indexed presence comment, rendering default comment, Throws documentation, JSONDiagnostic classification | Inspect 15 historically identified missing literal Throws sections against real behavior; no cosmetic API completeness claim; correct claims only |
| A06 | Guide integration, DocC landing and routes, executable example inventory and docs CI | Existing guide-curation guard retained; all 14 catalogs, public symbol/parameter coverage, executed README/DocC snippets and static site route/asset checks; zero unintended public graph delta |

Acceptance concept: a small explicitly scoped usability task trial may complement documentation tests; it is not inferred from API counts. Record task completion and error points without extrapolating general usability. No agent efficacy or time-to-first-success claim without observations.

## 6. DX-B — eleven bounded additive API candidates

The following names are **design labels, not final Swift signatures**. Derive labels, defaults, `throws`/`rethrows`, sendability and overloads from the actual authority. Never publish stubs or promote based on these names alone.

| ID | Owner | Proposed addition | Contract-specific witness |
|---|---|---|---|
| B01.1 | JSONParser | `parseWithReport(String)` | Same String admission/UTF-8 semantics and report as authoritative path |
| B01.2 | JSONParser | `parseWithReport(Data)` | Same Data admission/copy accounting, strict UTF-8 failure and statistics |
| B01.3 | JSONParser | `parseDocumentWithReport(Data, source:)` | Source identity, spans, malformed bytes, ownership and representation parity |
| B02.1 | JSONWriter | `writeStringWithReport(JSON)` | Exact output and bounded integer policy; accounted bytes/representation conversion |
| B03.1 | JSONSchemaCompiler | `compile(raw JSON)` | Single compile, same registry/options/diagnostic identities and resource ledger |
| B03.2 | CompiledJSONSchema | `validateWithReport` | Reused plan, identical Basic verdict/report, limits, cancellation |
| B03.3 | CompiledJSONSchema | `validateDetailed` | Same Detailed tree, typed locations and invalid/operational distinction |
| B03.4 | CompiledJSONSchema | `validateDetailedWithReport` | Same Detailed output, cap and cumulative statistics; no second validation |
| B04.1 | CompiledJSONPath | `evaluate` | Same RFC 9535 ordering, repeated matches, exact paths and finite execution |
| B04.2 | CompiledJSONPath | `evaluateWithReport` | Same stats, failure precedence, plan reuse and budget |
| B05.1 | JSONPatch | `applyingWithReport(to: JSON)` | Same staged operation and removed-root vs JSON-null outcome; atomicity and caps |

For each family: review canonical authority and representation-specific admission; design exact forwarding/projection; introduce public baseline and boundary controls first; implement only admitted API; compare actual compiler graph; run focused and external-consumer tests, then integrate. Plain existing methods may become projections only where identical semantics, error order and accounting are demonstrated. Do not force identical implementation paths for distinct representations if that adds a copy or bypasses accounting.

Common minimum qualification matrix per admitted family (expand exact cases after design): success/empty, malformed/invalid where relevant, exact Unicode/numeric/presence behavior, limits N/N-1 (and zero/overflow where supported), exact error family and precedence, statistics parity, cancellation during meaningful owned work, repeated/parallel immutable plan reuse as applicable, old and new overload/literal/`nil`/generic inference probes, ordinary external compiler-negative package-boundary tests, no hidden extra pass or root admission. Use real public calls and independent expected outcomes; supplement with implementation instrumentation only where necessary. Test unsupported assumptions rather than relying on wrapper-to-wrapper equality.

B06 integration: verify all admitted candidates and explicit non-admission dispositions; external composition through minimal product imports; exact API graph additive review; full required PR checks. No change to report-first Navigation/Inspection, certification or streaming completion semantics.

Adjacent review register B-X: Codable Data decode/encode reports, labelled integer factory, `mapResult` with explicit caller-work contract. These are not part of the eleven and do not enter automatically.

## 7. DX-C — cross-product architecture decisions

All tracks require separate G1 decisions before code; proposed priority is C01 → C02 → remaining selected tracks. Each decision can be admitted, revised, deferred or rejected, with a durable reason. Selection is based on actual consumer workflows rather than API count.

| Track | Architecture question | Required witnesses / constraints |
|---|---|---|
| C01 typed locations | Reuse `[JSONLocationComponent]` as authority; bounded cursor selection and explicit Pointer conversion; query to source-map/annotation composition | Key/index distinction, exact scalar identity, escaping, numeric keys, absent/null, negative indices, root-dependent Pointer reverse conversion, stale/absent spans, ownership; never claim lossless round-trip without root/context |
| C02 diagnostics | Structured adapter/protocol for library-owned errors, stable family/code, optional resource and typed location | Existing errors and cancellation unchanged; invalid validation verdict not thrown error; no arbitrary payload/caller-description disclosure, no careless extension of closed enums; compatibility and privacy/size bounds |
| C03 collection | Explicit finite complete collection for Transform and Streaming where justified | One cumulative ledger, retained/result limits, N/N-1, EOF and completion, terminal error/cancel, staged/atomic publication only where promised; no unmetered array wrapper or hidden caller work |
| C04 rendering policies | Named equivalent factories for existing finite options only if useful | Exact output and defaults, CSP/link/preview/export policy, byte-equivalence when promised, Apple availability unchanged; no implicit relaxation |
| C05 CLI JSONPath | Distinct RFC 9535 command rather than changing existing Transform `query` | Design output (including duplicates and paths), stdin/EOF, parser errors, budget/stats/report, deterministic output, exit codes, existing command compatibility and CLI identity; no automatic admission or new CLI dependency until reviewed |

C06 cross-product verification: executable examples exercising selected interop; integration graphs remain acyclic and optional; no core import/re-export of optional modules; publish a decision ledger showing exactly which C designs enter 1.12. No implied obligation to implement every brainstormed design.

## 8. Orthogonal post-release work and issues

- #134 merge is the baseline dependency, not a new library release. Stable Pages publication after main's complete native gate is separately observed. Do not infer publication from green PR docs.
- [#105](https://github.com/ThorFuchs/Swift-JSON/issues/105) describes the unpublished 0.3.0 predecessor. Preserve it until its outstanding publication obligations have an explicit successor/disposition; propose updating it to 0.4.0 or creating a linked successor after review, not publishing obsolete assets. Kit 0.4.0 recipe qualification is PASS (22 markers, all 13 imports, Debug/Release 125/125 each, 72 source bindings, 23 acceptance tests, deterministic ZIPs). External manifest JSON Schema validation, host discovery/installation, real isolated agent tasks and publication are distinct open gates. The 31 evaluator prompts are not executed trials. Tag kit separately (`--latest=false`) only with authorization; 1.11.0 library tag/assets remain immutable.
- [#80](https://github.com/ThorFuchs/Swift-JSON/issues/80) remains open: macOS 14/iOS 17 deployment floor and RFC 3986 URI resolver decision. Current package remains macOS 15/iOS 18. Older historical qualification does not qualify 1.12. If later admitted, require independent full current-product availability and runtime matrix, explicit resolver decision, matched performance and documentation; do not mix it silently into DX.
- Downstream inputs (Swift-MCP-SDK, Swift-Liquid or other consumers as relevant): accept concrete source-bound requests; test exact-tag fixtures/minimal imports. Do not force downstream adoption of development branch or invent requirements.

## 9. Qualification, compatibility and evidence

| Dimension | Required evidence at actual release candidate |
|---|---|
| API/SemVer | Fresh compiler graph against exact 1.11 tag; no removal, narrowing or unreviewed changes to previous semantic metadata; separate intentional additive graph records; old consumer source builds; overload/literal/generic and availability probes |
| Resource semantics | All existing 49 core caps; per-family finite metrics, N/N-1 and failure order; no second admission, hidden extra parse/compile, unmetered representation conversion or output accumulation; exact existing corpus policies |
| Native | Current supported macOS/SDK + Swift 6.4+ and Xcode selection; Debug/Release full discovery, ASan, TSan sharing, strict memory safety, composition, platform-floor, DocC and appropriate archive |
| Linux | Ubuntu pinned supported Swift image on arm64 and x86_64; full normal/safety/composition, independent reproduction, exact module and case maps |
| WASI | Full standard matching Swift.org toolchain and WASM SDK; Node and WasmKit with their separately documented scopes, module integrity, corpus and resource tests; no scoped lane substituted for full |
| Documentation | 14 catalog baseline unless a specifically admitted design changes it; exact authored API coverage; executed README/DocC examples, static route and assets, minimum imports; site deploy separately verified |
| Independent conformance | Pinned RFC 9535 CTS and JSON Schema corpus with existing exclusions separately classified; historical 753/753 JSONPath CTS result is not new release evidence; preserve exact policy fixture identities |
| Archive | Full Git-free native child replay on exact source, deterministic construction, complete manifest, null child Git identity, byte-equal rebuild after execution, independent artifact audit; automatic archive-pr alone insufficient |
| Performance | Matched idle supported host, immutable baseline/candidate, identical workloads and toolchain, repetitions and raw samples; review current 10% trigger and changed hot paths; no uncontrolled CI timing claim; prior release waiver not inherited |
| Custody | Actual commit/tree, source manifest, toolchain versions, exact run/attempt/job/artifact IDs, complete commands/exits/receipts/raw hashes, test identities, exclusions, source identity, public asset hashes; no missing/synthetic success |

Inspect and retain every failed/cancelled attempt. Retry unchanged head only for justified infrastructure failure; do not reset acceptance counters or lower safety. Distinguish observation errors, preparation, focused PASS, integration PASS and release PASS. Qualify new source after material change; reuse only exact applicable evidence with recorded scope.

## 10. Release train

| Sprint | Exit |
|---|---|
| R01 scope closure | Approved API/interop decision register, all admitted changes integrated, optional dispositions and issue status, no incomplete promised increment |
| R02 freeze | Advance version and existing CLI identity using authoritative generator; update release notes and docs; no last-minute API changes; freeze exact candidate commit/tree/manifest |
| R03 qualify | G4/G5 full source-bound evidence, independently audited artifacts, discrepancy/hold ledger empty or explicitly authorized scoped disposition |
| R04 admit | Maintainer authorization, normal protected merge with expected head; independently verify actual main commit/tree vs qualified source; do not assume merge-test SHA equals main |
| R05 deliver | Local guarded annotated tag + release draft with deterministic assets and public qualification receipt, verify downloaded bytes/digests, explicit publication; no rewrite of existing tag/assets |
| R06 post-release | Exact public SwiftPM version consumer Debug/Release, stable Pages, Developer Kit refresh pinned to immutable 1.12 tag and source bindings; independent host gates and separately authorized kit release; close roadmap issue only with actual dispositions and evidence |

## 11. Proposed first implementation sequence

1. Finish #134 only after normal checks and draft transition, with expected-head protected squash merge consistent with prior #132. Verify actual main; record stable Pages separately.
2. Ratify this execution-plan scope and start DX00.1–DX00.5 on exact protected main; keep the existing approved roadmap authoritative until the detailed plan is reviewed. Do not code public APIs yet.
3. Run DX-A guide work and DX-B family designs in parallel where independent; combine example changes with verified implementation only after each admission. Keep documented examples honest about currently shipped 1.11 versus development APIs.
4. Review B01 parser architecture first (representation/copy accounting is the sharpest shared design risk), then writer, schema, JSONPath and Patch. Review C01/C02 from actual consumer examples, not as preapproved implementation.
5. Integrate with bounded CI concurrency and preserve exact-source admission. Complete R01–R06 only once required scope and gates are truly closed.

## References and evidence boundaries

- [Published release](https://github.com/ThorFuchs/Swift-JSON/releases/tag/1.11.0) and [publication record on #134](https://github.com/ThorFuchs/Swift-JSON/blob/eb4d0a101f480b1971972d66e1066124c58f8f39/Documentation/Qualification/Release1.11Publication.md).
- [Developer-surface checkpoint](https://github.com/ThorFuchs/Swift-JSON/pull/132#issuecomment-7594954107), [roadmap issue #133](https://github.com/ThorFuchs/Swift-JSON/issues/133), [exact-tag audit #134](https://github.com/ThorFuchs/Swift-JSON/pull/134#issuecomment-7602305671).
- [Maintenance CI contract](https://github.com/ThorFuchs/Swift-JSON/blob/eb4d0a101f480b1971972d66e1066124c58f8f39/Documentation/Qualification/MaintenanceCI.md), [1.11 historical qualification](https://github.com/ThorFuchs/Swift-JSON/blob/eb4d0a101f480b1971972d66e1066124c58f8f39/Documentation/Qualification/Release1.11.md), [manifest](https://github.com/ThorFuchs/Swift-JSON/blob/eb4d0a101f480b1971972d66e1066124c58f8f39/Package.swift).
- Prior exact candidate receipts are recorded evidence, not newly executed in this planning session. No 1.12 source, CI run, API admission, tag or publication is produced by this plan. No repo write of this proposed plan has been made.
