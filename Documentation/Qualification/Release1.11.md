# Swift-JSON 1.11.0 — R01 integration and R02 admission

Status: **versioned integration candidate / HOLD; not published.**

## Source integration and scope

Current protected main at integration preparation:
614cf2dc3c07ada749004a09ce883ca3c45faa65.
The exact D02-R1 parent 40488b1d1fe6b60985f454429b4ebeb4e67a194d, tree d1ef4e3f1571fc4ad8b9d2ea3510cbe917f7d8d8,
is 28 commits ahead, zero behind, 82 changed files relative to main.
Integrate once against main, not via a sequence of intermediate merges.
The existing development PRs retain their original review and custody scope.
PR #110 was the earlier parallel Q00 proposal; the combined #111 path
carries the query work. Verify ancestry of each included head at promotion;
do not infer inclusion of unrelated proposal heads merely from PR numbers.

The predecessor chain comprises #109, #111–#121, #123–#129, with Q00 through
Q03.3, D01 and D02 implementation/qualification and targeted harness recovery.
Do not close or delete branches until the integrated tree is admitted and
actual ancestry/content inclusion is reviewed. Preserve protected main,
required check contexts, no force push and no publication as a side effect.

Version metadata and the existing explicit CLI version witness advance
1.10.0 -> 1.11.0. The official generator was executed locally against
all 248 generator-input byte preimages recovered from the D02.3 native
archive-pr artifact 16351303008. All these byte hashes exactly match R1
source-preflight artifact 16402900712. The R1 receipt commit
2b90ad293f5c70e0f985f2442a57055c56e6be8f has the same tree as the R1 head.
Only CLIReleaseVersion.swift changes among generator inputs; new identity:
eadde5467565f144e16b82a5afc58689c0f1b47b3c9b08e2e3c3999742704480.
All source, documentation and tests in this versioned candidate still require
independent qualification. The new Git tree/commit are recorded in the PR
and subsequent evidence; no self-referential commit hash in source.

## Observed predecessor evidence

D02.3 head e1826f5ddf4993379a12223d2460dfbd9e0f5cf2:
[Native CI](https://github.com/ThorFuchs/Swift-JSON/actions/runs/48419373613)
and [Linux CI](https://github.com/ThorFuchs/Swift-JSON/actions/runs/48419373449)
completed successfully. Full root Debug/Release and ASan:
1,184 macOS / 1,168 per Linux architecture; TSan 74/73 respectively.
109 schema functions and 408 parameter invocations per full native/Linux run.
Both architectures' D02.3 ASan corpus/cancellation/ownership and composition
receipts were independently replayed. JSONPath public gate passed on all
three platforms. The operator's local exact-binary CLI limits R1 replay
passed 33/33, sixteen metrics, with inherited interactive parent stdin.
This is operator-provided evidence recorded on #129.

R1 source preflight passed in both official workflows.
R1 Native docs artifact 16401947625, same R1 source manifest as artifact
16402900712, records 14 catalogs and 1,835/1,835 authored public declarations
documented: JSON 447, JSONSchema 192, JSONPath 22; remaining modules as
in the actual coverage receipt. No new compile result is inferred for R01.
The complete R1 execution matrix was still running at preparation.

## Required final-source admission

| Gate | State at R01 preparation |
| --- | --- |
| Source identity, public inventory, harness | Pending candidate CI |
| Native/Linux full behavior, safety, composition, docs, platform floor | Pending candidate CI |
| JSONPath independent CTS, API inventory and external consumer | Pending candidate execution |
| Detailed independent corpus and authored witnesses | Pending candidate execution |
| Public compatibility with published 1.10.0 | Pending compiler API-diff review; distinguish package-only findings |
| Full WASI SDK/host runtime qualification | NOT RUN on candidate; 6.4.2 toolchain and exact SDK required |
| Git-free full native archive reproduction | NOT RUN on candidate; archive-pr is insufficient |
| Controlled performance or explicit scoped maintainer exception | HOLD; prior release exceptions not inherited |
| Version tag, public assets/checksums, exact-tag consumer | HOLD; separate maintainer action |

Expected complete discovery on this source: 1,184 native, 1,168 Linux,
1,080 WASI functions; 408 native/Linux and 371 WASI parameter invocations;
74 native / 73 portable shared functions. Use the exact module maps, not
just totals. Python harness 41 tests; event receipt harness 19.
Thirteen libraries, one CLI, fourteen catalogs, empty root dependency graph.
The 49 resource-cap and pinned external-corpus policies remain unchanged.

## WASI and full archive execution

Use the existing unmodified lanes on the exact candidate (or the final
integration commit if its source differs). Full `Scripts/ci.py --lane wasm`
requires Swift.org 6.4.2, matching swift-6.4.2-RELEASE_wasm SDK, WasmKit and
Node, as documented in [WebAssembly](../Architecture/WebAssembly.md).
Do not use the scoped wasm-qa lane to claim full qualification.
The complete `Scripts/ci.py --lane archive` uses Git-free full-native
reproduction with byte-equal archives; automatic archive-pr only proves
the independent consumer scope. Execute the full lane on macOS/SDK 27+
with supported compiler. Keep raw logs, source and binary hashes, source
unchanged receipts and actual result states. Finalize from one consistent
candidate; do not substitute a successful predecessor for its successor.

## Developer Kit sequencing

The existing kit 0.2.0 and its validator intentionally bind published 1.9.0
and exact commit/tree, with fourteen recipes and fifty immutable source
bindings. Changing this pin inside the library candidate to that same
candidate's eventual commit would be self-referential. Preserve the existing
kit as explicitly historical. The post-tag kit refresh will bind actual
1.11.0, add tested JSONPath, Detailed diagnostics, opt-in integer spelling,
and the five 1.10 exact interchange recipes, update all version/product
maps, regenerate compatibility hashes from the published Git objects,
validate deterministic plugin/skill ZIPs, and run independent exact-version
Debug/Release consumer recipes. Do not claim this refreshed kit yet.
No MCP dependency pin change before the library tag and consumer verification.

## R03 hygiene review

See the [source-bound hygiene record](Release1.11Hygiene.md) for the documentation,
codebase and Developer Kit review. A changed candidate needs its own receipts;
predecessor passes remain historical.

## Release authority

Keep latest stable links, badge and install requirement at 1.10.0 until
publication. The final candidate notes and changelog describe the proposed
1.11.0 scope without asserting a tag exists. Follow [release process](../../RELEASING.md):
review actual final CI, WASI, archive, API compatibility, performance disposition,
documentation and asset custody before explicit maintainer authorization
of the immutable version tag/release. Post-publication stable metadata and
exact-tag consumers belong to the release follow-up. No publication,
performance waiver, merge or release admission is performed by R01.

## R02-WASI R1 — explicit compiler continuations (candidate; HOLD)

Exact R01 parent 116efc82150a366d3d69f977cb514871cdb071b5, tree 15e69b59cc0be436a1c9f9bcf2753381d5721cf6.
Official Native and Linux qualification completed success. The Studio's
fresh exact-head WASI Debug build produced fourteen integrity-verified root
test runners. JSONPath runtime trapped in the recursive grammar compiler.
The same nestedFilterCombinedGrammarDepthIsInclusive test failed under
both Node and WasmKit with the default binary; the other three isolated
tests passed under both engines, including the 753-case independent CTS.
The experimental larger-stack binary passed Node and, with an explicit
4 MiB interpreter stack, WasmKit. The supplied partial transcript does not
prove the exact linked stack size or the baseline interpreter-only result.
These are stack-sensitive diagnostic observations, not a released host
configuration. Preserve all original receipts and logs; no stack flag,
scope reduction, test exclusion, or dependency change is admitted.

Replace recursive grammar descent with an explicit continuation driver;
retain the existing lexical helpers, scope limit 32, typed plan, grammar,
static typing, token/plan accounting, and structured refusal semantics.
Each live continuation owns 128 additional logical retained bytes and
each transition charges one compile work unit. Consuming continuation
values transfers owned arrays; no repeated recursive Swift call chain
is needed for nested filters. Logical bytes are not measured stack or
allocator bytes. Tight compile work/retention budgets can change; compiled
plan bytes remain identical for equivalent unrestricted accepted queries.
Extend the existing exact-depth test with N/N-1 compile work, compiled
plan and retention boundaries; no discovery-count changes.

Supplemental development test on an isolated Linux Swift 6.2.1 package
containing the actual JSON, JSONRegexRuntime, JSONPath sources and test
fixtures recovered from artifact 16402029938. All 1,622 archive file
hashes matched R01 source-preflight artifact 16403219774 before editing.
The reduced development manifest is not the supported release manifest.
Baseline 53/53 tests passed. Recovery 53/53 passed including CTS 753/753;
a local-only differential test comparing actual predecessor and successor
compilers additionally passed 1,278 query cases (697 identical accepted
AST/compiled-plan byte outcomes, 581 identical structured refusals).
No old compiler or differential fixture is included in release sources.
All these results are supplemental; supported Swift 6.4.2 Debug/Release,
strict safety, default-stack Node/WasmKit and full integrated CI, WASI
and archive qualification are still required. Evaluation is unchanged;
its own default-stack behavior must be observed before admission.

New CLI source identity regenerated using the official generator over the
verified full source archive:
433f6935f57c05dd01cd267671e04bb05d172b2a887122e634494d678f76371e.
No merge, tag, publication or performance exception.
