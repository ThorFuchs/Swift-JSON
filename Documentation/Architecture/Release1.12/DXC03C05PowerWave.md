# DX-C03/C04/C05 — complete operations, explicit policies, RFC 9535 CLI

Status: R0 implementation candidate, not API admission or release qualification.
Exact parent: `df31fab7e978f319593a2b313a7a5dba96e08bf2` (DX-C01/C02 R0).

## Design decisions

- C03: three explicitly finite complete collectors. `JSONTransformProgram.collectComplete`
  keeps the original execution, result leases and cumulative work/retention ledger.
  Each staged output charges the collection count and logical array/handle slots.
  A late provider error or cancellation returns no successful collection, but caller
  side effects are not rolled back. Strict NDJSON and root-array collectors use
  one fresh owned iterator driver; `maximumCount` is inclusive and must be below
  `Int.max`. The effective cap also respects `arrayItems`. Prior record reservations,
  including conservative parser residue, stay live across record resets; per-record
  bounds and cumulative stream work are preserved. EOF/framing completion is required.
  Generic value streams, RFC 7464 recovery and located-result collection are not added;
  use the existing incremental APIs. Logical retention is not physical RSS.
- C04: `staticSyntax` and `interactiveInspection` are factories on existing
  `JSONHTMLRenderingOptions`. The first explicitly chooses formatted complete
  syntax, disables inline formatting, previews and link activation. The second
  is equivalent to the original base options. Both preserve provided finite
  limits, theme and title. No renderer backend, enum case or default changes.
- C05: `jsonpath QUERY [INPUT]` is distinct from Transform `query`. Compile before
  opening document input, parse exactly one strict root through EOF, evaluate
  ordered occurrences, emit one compact LF-delimited record `{path,value}` per
  occurrence, including repeats and null. Empty selection is successful. Existing
  atomic file installation and stdout prefix-on-output-failure contracts apply.
  Compiler and evaluator consume and return the same noncopyable CLI meter on
  success and failure. Root admission is already owned by the strict parser;
  evaluator plan validation adds its conservative plan reservation without a
  second compilation. The original CLI limits and core caps both apply; bounded
  evaluator lists precede the CLI output result-count check. Adds one internal
  CLI target dependency on existing JSONPath, no external package dependency.

## Qualification contract

Five added public library methods, five membership relationships. The new
symbol-graph gate checks exact added declarations including generics and types;
then reuses the C01/C02, B and A guards. Cumulative expected supported inventory:
1,891 authored public declarations, 2,425 compiler symbols, 3,094 relationships.
Actual Swift 6.4+ graph extraction may reveal additional toolchain-specific
metadata or differences; do not approve them without review. The added spec is
materialized from a local compatibility compiler graph, not a 6.4+ graph.

21 new root test identities (including two new shared-state identities); expected
Native/Linux/WASI root counts 1,239/1,223/1,131; shared-state 81/80. WASI excludes
host CLI tests as before. No existing Swift test source or existing test identity
removed. All 49 finite metrics and 3 profiles preserved. Three independent
external executable targets, six required Debug/Release markers and three directly
curated source-bound DocC articles. Thirteen actual CLI subprocess cases with
fixed expected exits/bytes, including repeated occurrences, exact integer, empty,
filters, syntax before open, malformed tail, duplicate keys, usage, resource
limits, atomic file installation/failure and existing Transform behavior.

## Local evidence and open gates

Actual Linux Swift 6.2.1 scratch compatibility build succeeded after replacing an
initial noncopyable-meter recovery implementation rejected by the compiler with
explicit success/failure restoration. The scratch-only manifest floor downgrade
and pre-existing SchemaExampleDeterminism initialization workaround are not in
this candidate. Final focused tests passed 21/21 sequential and 21/21 parallel;
three external Debug targets ran with exact markers; 13 CLI subprocess cases passed.
Earlier C01/C02 compatibility parallel signal 11 remains unresolved and is not
closed by these focused passes. Local graphs confirmed five additions/links and
unchanged semantic graph for the ten overlapping prior local module graphs.
Supported toolchain native Debug/Release, full graph, Linux, WASI, TSan/ASan,
DocC, platform-floor, all prior runtime gates and release admission are still open.
The candidate is not yet a remote commit; no new API or release has been admitted.
