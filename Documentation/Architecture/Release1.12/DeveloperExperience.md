# Swift-JSON 1.12 — Developer Experience & API consolidation

Maintainer approved the roadmap direction on 10 December 2026 after the
R03 developer-surface review. Keep 1.11.0 on its frozen release track.
This roadmap records design work, not implemented signatures, release
admission, a performance waiver, or publication authorization.

## Baseline and authority

Review baseline: 1.11 R03 `08dc6c561f22c7b66b9e0ca3b30704f6a9205b01`,
tree `6f57b2b5885e6170228e6b2a72c2b83c2c68fcfc`, [review checkpoint](https://github.com/ThorFuchs/Swift-JSON/pull/132#issuecomment-7594954107).
The review mapped the qualified R02 compiler symbol graphs to 130 unchanged
authored-declaration source files on R03: 1,835 authored public declarations,
2,369 graph symbols, thirteen selectable library products and CLI, fourteen
DocC catalogs including the non-product JSONDSLCore support module. Of the
authored declarations, 1,010 are properties/enum cases, 272 types or aliases,
553 callable declarations. These are source-bound observations, not a usability
study or a forecast for the eventual 1.12 surface. Recompute the public graph
against the actual published 1.11.0 tag at the start of implementation.

Goal: make existing capabilities easier to discover, combine and use correctly.
No umbrella engine, optional-product re-export, implicit lossy conversion,
absent/null conflation, unbounded collection, or breaking public API removal.
Keep exact values, scalar identity, finite operation budgets, explicit EOF
and completion, immutable reusable plans, and terminal errors/cancellation.

## A — Developer Learnability (no new signatures)

- Organize a central Developer Guide around Everyday, Control and Expert usage.
- Use minimal product imports and executable short examples: strict parse/write,
  Codable, presence/scoped reads, one-node Pointer, RFC 9535 JSONPath, traversal,
  Transform, compiled schema/diagnostics, certified examples, framed streaming,
  Patch, structural Inspection, rendering/export, native Bridges and both DSLs.
  Explain that CLI query is Transform, not RFC 9535.
- Recurate JSONInspection around shape, snapshots, projections, graphs and
  stores, and JSONHTML around intent and explicit rendering policies. Explain
  source attachment, provenance, coverage, ownership, and platform-specific
  export without making expert concepts prerequisites for everyday tasks.
- Add a framing/completion chooser including RFC 7464; contrast Navigation,
  Pointer and JSONPath. Document exact conversion policies and the existing
  error-classification scope of JSONDiagnostic.
- Correct the historical E2 language in QuickEntryPoints, indexed lookup
  documentation, HTML default-options comment and the identified throws/rethrows
  documentation gaps. Verify claims against current implementation; a missing
  literal Throws tag is not necessarily undocumented failure behavior.
- Compile README/DocC examples, preserve guide-curation guard, keep all published
  APIs, and verify exact graph and documentation inventories.

## B — Bounded additive symmetry (11 proposed signatures)

Design and qualify each forwarding entry point. The following spellings denote
the intended surface; final signatures and defaults must be derived from the
authoritative operations and reviewed before implementation.

| Product / owner | Proposed additions |
| --- | --- |
| JSON / JSONParser | parseWithReport(String), parseWithReport(Data), parseDocumentWithReport(Data, source:) |
| JSON / JSONWriter | writeStringWithReport(JSON) |
| JSONSchema / JSONSchemaCompiler | compile(raw JSON) |
| JSONSchema / CompiledJSONSchema | validateWithReport, validateDetailed, validateDetailedWithReport |
| JSONPath / CompiledJSONPath | evaluate, evaluateWithReport |
| JSONPatch / JSONPatch | applyingWithReport(to: JSON) |

For parser/document/writer, share the exact representation-specific admitted
operation; plain methods become result projections where compatible. No unmetered
Data/UTF-8/String bridge, hidden second parse/compile, duplicate root admission,
new default policy, or dropped statistics. Plan receivers forward once with
explicit options or limits, preserving syntax/failure identity and cancellation.
Patch retains removed-root versus JSON null. Keep report-first coverage and
certification APIs where evidence is intrinsic.

Adjacent optional candidates (not part of eleven): Codable Data decode/encode
report pairs using the existing whole-operation meter, labelled
JSON.number(integer:) without conflicting literal overloads, and report
mapResult only with an explicit caller-work contract. No automatic admission.

## C — Cross-product DX (separate architecture decisions)

1. Typed locations: use the existing [JSONLocationComponent] as authority.
   Consider bounded typed JSONReadCursor selection, explicit Pointer conversion,
   and query-to-source-map/annotation guides. Pointer tokens lose key/index kind;
   reverse conversion needs the original root. Test exact Unicode, escaping,
   absent/null, negative indices, stale/absent source spans and ownership.
2. Diagnostics: consider a separate structured adapter/protocol for library-owned
   errors with stable family/code, optional resource and typed location. Retain
   specialized errors and cancellation; invalid validation verdicts are not
   operational failures. Do not extend existing closed enums casually or expose
   arbitrary rejected payloads/caller descriptions.
3. Complete Transform/Streaming collection: explicit finite retained/result caps,
   one ledger, EOF/completion, atomic publication where promised, cancellation
   and terminal errors. No plain unmetered array wrapper or hidden caller work.
4. Rendering and policy presets: document current options first; named factories
   only if they construct equivalent existing finite settings and prove byte/CSP/
   preview/link behavior. Do not silently change defaults or Apple export scope.
5. Possible RFC 9535 CLI command: independent product decision, not an alias of
   existing Transform query. Specify output format, repeated matches, typed/
   normalized paths, budgets, stdin/EOF and report semantics before building.

## Acceptance and release discipline

For each admitted increment: public external consumers with minimal imports,
existing overload/generic inference (including literals and nil), exact plan,
error and statistics parity where promised, N/N-1 resource boundaries, active
cancellation, Sendable/reuse, ordinary compiler-negative probes, no weakening of
test discovery or limits, and full Native/Linux/WASI/strict safety/DocC/full
archive qualification. Compare actual compiler public graphs against the
published baseline. Minor release remains additive; no removal, narrowing,
unreviewed enum growth or semantic default change. No performance claim without
matched evidence. Record any controlled-performance exception explicitly for the
actual release source.

First finish and publish 1.11.0, then refresh Developer Kit from its actual
immutable tag/commit/tree. The kit may include only APIs shipped in 1.11 (exact
interchange, JSONPath, Detailed diagnostics, bounded integer writing), with
version-bound source hashes, deterministic packages and exact-tag consumer
recipes. Keep new 1.12 APIs out until admitted and published.

Sequence A (learnability), B (eleven additive candidates), C (independently
reviewed interop designs; prioritize actual consumer use). Release contents
remain subject to separate design and qualification gates. Update this roadmap
branch against published main after 1.11; never integrate an earlier library
candidate by accident.
