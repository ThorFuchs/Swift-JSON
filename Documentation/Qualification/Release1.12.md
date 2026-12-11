# 1.12.0 — Integration and qualification candidate

Status: **HOLD for release admission**. The functional scope is frozen for this
integration. Latest published stable remains 1.11.0. Roadmap: issue #133.
This record defines gates and reports limited local evidence; it does not
publish a release, grant a new API contract or carry forward the 1.11 performance exception.

## IQ01 — Source custody and integration

The protected DX00/DX-A integration #135 was qualified by Native CI
[48678123656](https://github.com/ThorFuchs/Swift-JSON/actions/runs/48678123656)
and Linux CI [48678123682](https://github.com/ThorFuchs/Swift-JSON/actions/runs/48678123682).
The independent native-docs replay of artifact 16474262344 verified 1,676
source hashes, 48 guide witnesses, 50 commands and all 100 stdout/stderr
hashes, 6,078 compiled DocC archive members, 54 curated articles and all
1,835 authored public declarations. The normalized 19-graph inventory is
identical to the exact 1.11 semantic baseline (2,369 symbols, 3,037 relationships).
The protected squash merge is `27786bcd2302f0b5911fb4b8c68a9069da4ba8f7`,
with the identical qualified tree `d62c4da7240a4141650befcb35345b789d0f6bd9`.
The 1.11 tag and assets remain immutable. The new main push runs are separate.

The independently reconstructed source layers before IQ repairs are:

| Layer | Exact tree | Tracked files |
| --- | --- | ---: |
| DX00 | `2059a50a39753bb1da2f1ccbd5b9399da946d066` | 1,629 |
| DX-A | `d62c4da7240a4141650befcb35345b789d0f6bd9` | 1,676 |
| DX-B | `d14a0f18fbc94a3da358b56e230ff71937635208` | 1,692 |
| DX-C01/C02 | `df31fab7e978f319593a2b313a7a5dba96e08bf2` | 1,719 |
| DX-C03–C05 | `181a7f8a9e6f39fb708f8d63e563b0fbb5848595` | 1,739 |

All byte maps and Git trees were independently reproduced, with no deletions.
The B and C layers and IQ repairs are prepared as four distinct commits in one
new draft qualification PR on the protected DX-A merge, not individually
qualified remote releases. The final candidate tree is recorded outside the
source in the integration receipt, avoiding a self-referential identity.

## IQ02 — Reconciled architecture

Review the exact declaration/relationship specifications and design decisions:
[DX-B](../Architecture/Release1.12/DXBPowerWave.md),
[C01/C02](../Architecture/Release1.12/DXC01C02PowerWave.md),
[C03–C05](../Architecture/Release1.12/DXC03C05PowerWave.md).
The four distinct DX-B method names preserve previously unique untyped method
references. Typed locations preserve key/index identity with an explicit root
for Pointer recovery. Specialized diagnostic adapters project finite metadata;
no arbitrary caller text, implicit cross-module dispatch or stable wire format.
Complete collectors retain accumulated owned results in one ledger and return
only after verified completion; no rollback of caller side effects is promised.
Rendering presets construct existing policies. `jsonpath` is separate from
Transform `query`; output failures retain existing staging/prefix contracts.
No external dependency, new product, enum case, platform floor or resource
profile change. All prior tests remain, and the 49 metrics and three profiles
are retained. The candidate CLI version is 1.12.0, with regenerated identity.
The published kit and consumer installation examples continue to pin 1.11.0.

## IQ03 — Integration findings and actual local evidence

A combined compile exposed a throwing `span(at:)` inside a `#require` macro;
move the operation before the assertion, preserving all assertions. An earlier
C01/C02 signal 11 was reproduced in a combined sequential test at pre-canceled
patch-report creation. The stack again included `JSONWorkMeter.init`.
The selected internal repair delegates to a nonthrowing initializer only
*after* cancellation and limits validation, preserving check order and avoiding
meter allocation before either refusal. An intermediate scratch-only approach
that allocated before the checks was rejected. The existing codec test now
checks invalid limits and precedence of cancellation over invalid configuration.
No ownership annotation, unchecked concurrency or resource cap is relaxed.
The evidence supports an early-throw initialization/cleanup hypothesis on the
compatibility compiler, not a proven compiler defect or a 6.4.2 fix claim.
Preserve the original compile failure, crash and all recovery runs separately.

On Linux x86_64, Swift 6.2.1, a scratch compatibility copy (tools-version 6.2,
existing SchemaExampleDeterminism initialization workaround, selected DX tests
and regenerated scratch CLI identity) compiled and ran the exact 55 new test
identities after the two repairs, both in parallel Debug and parallel Release.
Both original event streams were independently checked for complete start/end
identities. The copy is not the supported source/toolchain. Its versioned CLI
passed 53 existing foundation subprocess cases and 13 new JSONPath cases.
The composite scratch external package built and executed all sixteen DX
consumer targets in Debug with exact expected markers and empty stderr.
The added IQ witness combines parse/report, ordered JSONPath hits, typed cursor
and source spans, Patch, diagnostic privacy, Schema valid/invalid verdicts,
Transform, complete streaming, writer and static HTML in one workflow.
These are local focused checks; full supported native/Linux/WASI and sanitizer
execution is mandatory and must use the unchanged 6.4+ manifest and all tests.

The final WASI lane additionally verifies exact portable DX completion names
per module and configuration; it checks WASM magic/size/hash at materialization
and rechecks each recorded module after execution. It retains all previous
root counts, 371 parameter invocations and scoped WasmKit/Node obligations.
Local synthetic negative controls are not WASI runtime evidence.

## IQ04–IQ07 — Mandatory gates on the exact final commit/tree

| Gate | Required evidence | Status at preparation |
| --- | --- | --- |
| Source / remote custody | Whole-source maps, actual history check, exact PR merge-test tree; official source preflights | Local source preparation; remote pending |
| Native / Linux | Both required workflows green, exact 6.4+ compiler, SDK/host receipts and all normal lanes | NOT RUN on integrated candidate |
| Discovery / safety | 1,239 native, 1,223 Linux, 1,131 WASI root identities/counts; native/portable shared-state 81/80; existing parameter populations; 49 cap outcomes; ASan, TSan, platform floor and strict memory safety | NOT RUN on supported integrated candidate |
| API / DocC / site | 14 catalogs, all previous semantics plus only 56 specified additions; expected 1,891 authored, 2,425 symbols, 3,094 relationships; all references, source-bound examples and 48 DX-A runtime markers; 32 B/C/IQ external Debug/Release markers | NOT RUN on supported integrated candidate |
| CLI / corpus | Existing exact CLI and independent suites plus 13 JSONPath process outcomes; final binary version and generated identity | Focused compatibility only |
| WASI | Full `wasm` lane, pinned Swift.org 6.4.2 SDK, standard stacks, raw receipts, portable DX identities and post-run module integrity | NOT RUN |
| Full native archive | Manual Native CI `workflow_dispatch`, full Git-free child reproduction, not scoped PR archive alone | NOT RUN |
| Controlled performance | Matched idle supported host: 12 existing workloads, equal configurations/inputs, actual hashes, variance and retention review at the existing 10% trigger | NOT RUN, no waiver |
| Admission | Review all open findings incl. supported pre-cancellation and concurrency; approve individual B/C public surfaces, exact source and evidence; protected integration and post-merge verification | HOLD |
| Release delivery | Separately authorized tag/assets, draft byte verification, publish and exact-tag consumer verification; kit refresh afterwards | NOT AUTHORIZED |

Do not infer supported compatibility from a successful scratch build or old
workflow. A failed gate requires retained RED evidence and a separately bound
successor; do not lower counts, allow missing graph metadata or reuse old green
receipts. If the merged tree differs, qualify the actual result anew. No
controlled performance disposition is inherited from 1.11.0.
