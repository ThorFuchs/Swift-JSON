# Swift-JSON 1.11 — queries and diagnostics

2026-12-09. Q00 contract candidate and private regex feasibility increment.
Status: PROPOSED / SCOPED_LOCAL_PASS / SUPPORTED_NATIVE_QUALIFICATION_NOT_RUN.
The release roadmap admits the feature direction, not a new product or a
complete public signature. Source base: consolidated PR #109,
`53a45e2188331449609417b268c2d3e75bd6cdef`, tree `7a6b741e8f4bdf9ec5b9fd26b33a2f0fb7e02a02`. Published 1.10.0 and maintenance 1.6.1
remain immutable. Work only in this repository; Swift-MCP-SDK consumes a
qualified official version and owns its own activation. Do not write to the
downstream repository or make a release/tag decision here.

## Scope and preservation

- Release 1.11.0: RFC 9535 JSONPath, Draft 2020-12 Basic (existing) and
  Detailed output, the opt-in integer writer, CI scope split, documentation
  and Developer Kit update. Preserve all prior public API and default output
  behavior, platform floors, Swift 6.4+ contract, empty root dependency graph.
- Proposed opt-in JSONPath library (fourteenth product) with independent
  compiler/evaluator; no public change in this checkpoint. AGENTS.md requires
  thirteen products until explicit product admission. Decide separate library
  vs extension to Navigation before manifest or public API changes. Prefer
  separate library, dependencies only JSON and package-private Regex runtime;
  reuse existing typed locations, scalar comparison and cumulative ledger.
  No Transform semantics, CLI expansion or custom function registry unless
  separately admitted. No new resource metric or default without review.
- Preserve compiled plan Sendability, one invocation-owned meter per operation,
  checked bounds before allocation, cancellation and source identity. Compile
  and evaluate separately with reports; composed helpers cannot reset the
  ledger. Retain ordered nodelists including duplicates, with exact scalar
  names and typed instance-relative locations. Object traversal uses the
  repository's deterministic member order (not a universal RFC guarantee).
  No JSON reparse, Foundation serialization or regex fallback.

## Contract and gate map

| Gate | Implementation obligation and independent witnesses |
| --- | --- |
| Q00 | Product/API/limit admission; regex dialect feasibility; frame-based Detailed design; no conformance claim. |
| Q01 | Strict UTF-8/Unicode scalar grammar, root/child and descendant segments, name/index/wildcard/slice/multiple selectors; exact signed integer domain, safe negative and reverse slices, ordered duplicate-preserving nodelists and RFC normalized paths. Boundary, malformed syntax, canonical-equivalent key and root witnesses. |
| Q02 | Typed filter expressions and precedence, singular/root/current queries, Nothing distinct from null, existence independent of value truthiness, mathematical comparison, length/count/value/match/search. Reject ill-typed queries at compile time. I-Regexp admission and matching use shared bounded engine; invalid regex argument returns false, operational exhaustion and cancellation propagate. |
| Q03 | Pinned independent RFC 9535 CTS revision, original license/notices and SHA-256; every case disposition and allowed object-order alternatives; zero unclassified exclusions. Native Debug/Release, safety, portable Linux ARM64/x86_64, WASI and public Consumer coverage; exact workload/retention/cancellation tests. |
| D01 | Hierarchical output captured at actual evaluation/return edges, not reconstructed from flat issue paths. Additive public entry point proposed; preserve existing exhaustive switches over JSONValidationOutput flag/basic. No second validator. |
| D02 | Draft 2020-12 output schema and semantic oracles: branch validity, failed/successful annotations, anyOf/oneOf/not/if/then/else/contains, refs/dynamicRefs, nested resources, URI fragments and exact locations. Meter output before retention; strict and best-effort incompleteness distinct from validity and operational failure. Existing flag/basic values and accounting protected by exact regression controls. |
| R01 | Integrate on #109 lineage, reconcile all product/API/discovery inventories and generated CLI identity, migration notes, DocC, public consumers and Developer Kit. Both canonical CI gates and protected legacy aliases until ruleset migration. Independent full Git-free release archive and all RELEASING.md requirements on exact versioned source; no publication from a scoped receipt. |

## Regex feasibility: Q00a

RFC 9535 sections 2.4.6 and 2.4.7 require whole-subject and substring matching,
respectively. Existing RegexCompiler is the ECMAScript dialect owner, and
RegexVM already meters scalar work, backtracking and live state. Q00 adds a
package-private matchesEntire entry point to the existing program. A root
goal with an unconsumed suffix retries alternatives at the original start;
nested assertion goals remain unaffected. Existing search remains the default.
This avoids string-wrapping a pattern or duplicating a VM. No I-Regexp
compiler or public JSONPath feature is implemented by this increment.

RFC 9485 section 5.3 exposes a concrete dialect difference: unescaped dot
outside a class must admit U+2028/U+2029, unlike the current ECMAScript
instruction. I-Regexp grammar also differs in escape and group admission.
Q02 must either add an explicitly scoped dialect parser mode to the current
compiler or a metered grammar adapter with exact mapping; do not silently
reuse ECMAScript grammar or globally alter schema regex semantics. Audit
Unicode category spellings, reserved syntax, quantifier and class behavior,
and invalid-pattern vs resource-failure classification. FullMatch alone is
not proof of RFC 9485 support. Pin the CTS and its license before importing;
no exact current CTS count is asserted here.

## Detailed feasibility: Q00b design, not yet implemented

JSONSchemaEvaluation owns an explicit stack and Frame.Return captures the
actual return cause. Its current accept/merge/release flow discards failed
branches in successful compositions and flattens selected issues. A later
adapter cannot recover all required output structure from those arrays.
Capture optional bounded hierarchical output at assertion, dispatch, return
and composition-decision sites before information is released. Test whether
the condensed Detailed structure can be built with a flat arena and bounded
iterative projection. Keep evaluated-properties/items and annotation semantics
separate from diagnostic ownership. Reuse actual locations and reference
scope, preserve omission policy and accounting. No Verbose or modern
hierarchical output dialect claim beyond Draft 2020-12.

## Source and execution evidence

Qualified writer archive artifact 16298031976 (ZIP SHA-256
4087c3671ab69951dd0ffa3c886a5c16d356a4c5a0cc7ddd916d96d3df7b7c3a,
archive SHA-256 ab94c4ca5fc409f07ede48b4524664a281c188830cc2c7663585a7a872c7fd5b).
All 1581 source manifest entries independently verified. Package.swift,
Sources and Tests subtrees of writer and combined base are identical.
Local Linux x86_64 Swift 6.2.1, language mode 6. A separate minimal SwiftPM
manifest (tools 6.2; only original JSON, JSONRegexRuntime and test sources)
compiled the changed exact source; the published manifest was not modified.
Both new tests passed. Initial whole-suite run passed 17/18 functions but
failed to locate the original differential fixture in the isolated package.
After copying the original fixture unchanged, swift test -j 4 passed all
18 functions, including the 442-pattern/31824-case differential test and
existing cancellation/concurrency/retention witnesses. Two appended tests
exercise 14 matching vectors and aggregate work/exhaustion. Native/portable/
WASI root discovery expectations increase only JSONRegexRuntimeTests 16 to
18; actual supported host counts remain pending. Generated CLI identity
regenerated with the unchanged source generator and checked; no new public
signature, product, dependency, supported-platform or resource-policy change.
Exact tested source and test blobs: 5455b0ee629fe83bd6a4ac7719fe1eaa540e5c2c, 9862a563675dac78ade07b86e03692a8b313d844, f9a3c50cedc52339e9fee89e2643d920fe20ae35.
Full Swift 6.4+ build, combined hosted qualification, Release/ASan/TSan/WASI,
I-Regexp admission, JSONPath evaluation and Detailed output remain NOT_RUN
or NOT_IMPLEMENTED. Historical receipts do not transfer to this source.

## Authorities

- https://www.rfc-editor.org/rfc/rfc9535.html
- https://www.rfc-editor.org/rfc/rfc9485.html
- https://json-schema.org/draft/2020-12/json-schema-core
- https://github.com/jsonpath-standard/jsonpath-compliance-test-suite
- Existing [Release Roadmap](../../ReleaseRoadmap.md) and
  [Resource Limits](../ResourceLimits.md).
