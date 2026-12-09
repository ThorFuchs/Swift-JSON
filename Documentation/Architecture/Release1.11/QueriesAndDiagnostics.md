# Swift-JSON 1.11 — queries and diagnostics

**Q00: development contract / public API and release admission remain open.**
Established 2026-12-09 on the maintainer-authorized 1.11 development track.
The independent integration checkpoint is PR #109, commit
`53a45e2188331449609417b268c2d3e75bd6cdef`, tree
`7a6b741e8f4bdf9ec5b9fd26b33a2f0fb7e02a02`. Published stable remains 1.10.0.
No merge, tag, publication or MCP dependency pin change follows from this plan.

## Authority and ownership

[Roadmap](../../ReleaseRoadmap.md) defines RFC 9535 JSONPath independent of
Transform, finite budgets, and Draft 2020-12 Basic and Detailed schema output.
Keep the existing JSON value/number/key identity, strict JSON codec, bounded
comparison, immutable registry/compiler and one evaluation engine. The
new query language must not be a Transform alias, a second JSON representation,
or a Foundation serialization/regular-expression fallback.

The proposed public product is opt-in JSONPath. First develop a package-internal
target with only JSON as its dependency; add the existing private regex runtime
only when Q02 proves the I-Regexp integration. The current thirteen public
products remain unchanged; no public query symbol is admitted in Q01.1.
Swift tools/compiler 6.4+, language mode 6, macOS 15/iOS 18 deployment floors,
Linux ARM64/x86_64 and WASI qualification obligations stay in force.
Zero external root dependencies. Public product and API promotion require
maintainer admission, independent consumer and compiler-derived API review.

## Q01 — query core

Authority: [RFC 9535](https://www.rfc-editor.org/rfc/rfc9535.html),
sections 2.1–2.5 and 2.7. Q01.1 compiles root, child and descendant segments,
exact name/index/wildcard/slice selectors and selector lists. Preserve occurrence
order and duplicates in the immutable plan. Use exact JSONKey scalar identity;
allow only the quoted-name escapes of the query grammar. Use Int64 for selector
integers with the RFC I-JSON bound, independent of host Int width; convert to
runtime array indices only after range checks. Preserve omitted slice components
and explicit zero step. Filters are a named development refusal in this slice.
No evaluator, public query API, normalized result path claim or RFC conformance
claim follows from syntax admission.

Q01.2 adds evaluation: apply each selector in order to each input occurrence.
Array order and preorder descendant visitation are mandatory; choose deterministic
object insertion order without implying that the RFC prescribes it. Preserve
duplicate node occurrences and distinguish null from absence. Negative indices
and slices must handle clipping, reverse order, omitted versus explicit negative
bounds, and zero step without arithmetic overflow. Return unchanged JSON values
and typed JSONLocationComponent paths; normalized strings use RFC 9535 canonical
escaping. A path is source-relative, not a forged mutable node handle.
Admit a document once per invocation; the compiled plan is immutable, Sendable
and re-admitted to execution limits. Use bounded exact lookup and comparisons,
not unmetered String or JSON equality. Use explicit traversal frames and release
scratch on ownership end; report successful complete results only.

### Resources

Use the existing noncopyable JSONWorkMeter in core domain with the existing
compileWorkUnits/compiledPlanBytes ceilings for query compilation. No new public
resource enum cases or independent ledger. Charge source UTF-8 before append;
each decoded byte charges keyBytes, aggregateTextBytes and retainedBytes.
Integer tokens charge the existing digit/token capacities. Retain the compiled
root and each segment with logical frame weight, each selector with logical node
weight and each decoded key payload with its byte weight. Charge compiled-plan
bytes in addition to retained bytes before publication. Source and temporary key
scratch consume retainedBytes until released; work is cumulative and includes
copying, scanning, decoding and key hashing. Check cancellation at operation
entry, in charged loops and before success. These are logical weights, not RSS.
For evaluation add a reviewed mapping of plan admission, traversal frontier,
path creation, occurrence counts and output bytes to existing quotas. Do not
allow nested selectors, filters or regex evaluation to reset the ledger.
A terminal operational failure is not an empty match list or a false predicate.

## Q02 — filters and I-Regexp

Map RFC 9535 filter grammar, precedence, singular queries, current/root bindings,
Nothing versus null, exact comparisons and function typing before implementation.
Use the five standard functions length, count, match, search and value. No
Transform functions leak into this language. Inspecting the existing RegexParser
shows anchors, assertions, captures, named/backreferences and broad escape
handling. [RFC 9485](https://www.rfc-editor.org/rfc/rfc9485.html) is a different
dialect; reuse the native bounded program/runtime only after a checked grammar
and Unicode/dot/class/full-match versus search semantics are verified. No
unbounded fallback or silent restriction of the required Unicode categories.
Invalid patterns and operational budget/cancellation failures are distinct.
Q02 stays open; no I-Regexp compatibility is inferred from this source review.

## Q03 — query qualification

Pin the independent [JSONPath compliance test suite](https://github.com/jsonpath-standard/jsonpath-compliance-test-suite)
revision, digest, license and case inventory before importing. The exact suite
population is not yet verified. Retain every existing case; report unsupported,
invalid and evaluated results separately. Cover typed paths and occurrence order,
resource boundaries and overflow, cancellation, repeat/concurrent plan ownership,
negative grammar and independent consumer use across supported platforms.
CTS qualification and a resource/complexity review precede public promotion.

## D01/D02 — schema detailed output

Existing JSONValidationOutput flag/basic, issue/annotation coordinates and
Evaluation Frames are authoritative. Maintain existing validity, annotations,
error and budget semantics. Capture optional hierarchical evaluation evidence at
actual frame entry/exit, including reference/application/branch ownership,
rather than inventing a hierarchy from flattened issues. Map valid/invalid
applicators, discarded branches, repeated and dynamic references and incomplete
diagnostics against the [Draft 2020-12 output requirements](https://json-schema.org/draft/2020-12/json-schema-core.html).
Review the additive API alternative to adding an exhaustive-switch-breaking
public enum case; no public API decision or evaluator change in Q00/Q01.1.
Bound live tree and emitted output in the same invocation ledger; best effort
must retain explicit completeness state and never claim complete output.
Retain existing flag/basic exact-output and validity tests. Qualify against
the pinned output schema plus independent semantic vectors.

## R01/R02 — release gates and MCP interface

Keep PR #109 independently qualifiable; it already contains the opt-in bounded
plain-integer writer and both CI consolidation stages. The MCP control tower
consumes only the eventually published version and its exact qualified public
contract. No branch dependency or new SDK workaround. Q00/Q01.1 and later
feature changes use stacked PRs against a pinned parent. Preserve the existing
source/preflight, exact inventory, Native/Linux, archive and security gates.
At promotion reconcile AGENTS, product/dependency graph, coverage, WASI,
developer kit, DocC, changelog, generated CLI identity and exact discovery
inventory. Verify the exact versioned source and full independent archive replay.
The release remains human-gated; the full planned scope is not yet qualified.

## Q01.1 development evidence — 2026-12-09

Source and tests introduce only an internal JSONPath target and JSONPathTests.
The local test fixture was obtained from the successful #106 native-archive
artifact 16298031976 (ZIP SHA-256
4087c3671ab69951dd0ffa3c886a5c16d356a4c5a0cc7ddd916d96d3df7b7c3a).
All 1581 source manifest entries were verified. The exact JSON core subtree
80f447ee89c0d323fe15ffcb10c5a4b62bccc8f7 equals #109; the writer and #109 Sources
trees and original Package.swift/discovery preimages match. Use the unchanged
CLI identity generator after adding the source/manifest.

In a temporary minimal Swift 6.2.1 Linux x86_64 package (Swift language mode 6,
only the exact JSON module, candidate JSONPath source and tests; separate
tools-version 6.2 manifest), the first compile rejected storing the noncopyable
meter in a Copyable parser. The parser now is explicitly noncopyable. The first
executable run on this older, unsupported compiler crashed during a pre-cancelled
JSONWorkMeter initializer; this is not a supported-host defect determination.
An explicit cancellation and configuration precheck before meter initialization
was added without editing JSON core or weakening the cancellation assertion.
The final Debug command swift test --jobs 2 executed all eight new Swift Testing
functions, exit 0. The independent optimized build reached the local execution
time limit after compiling the JSON and JSONPath modules; release tests NOT_RUN.
Full supported Swift 6.4+ Native/Linux/WASI and whole-root integration remain
unqualified. Do not equate this local focused Debug run to release admission.

Update only the three root function inventories by eight JSONPathTests functions
and add JSONPath to the coverage module denominator. No previous test counts,
parameter cases or coverage mappings are removed. Hosted runs must verify the
actual new inventory. No public products, JSON core or existing tests changed.
The candidate is a syntax compiler, not a conforming evaluator.
