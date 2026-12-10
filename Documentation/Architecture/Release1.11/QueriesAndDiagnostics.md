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

## Q01.2 — bounded non-filter evaluation candidate (2026-12-09)

**DEVELOPMENT_CANDIDATE / FOCUSED_DEBUG_PASS / SUPPORTED_HOST_QUALIFICATION_OPEN.**
Stacked on Q01.1, commit `cd3092943cacdac5b3d7f8d9faa8acd1538a83a4`, tree `f853e57d61201042a7248093f7ae358a362fe20d`.
No existing Swift source, public product, manifest, external dependency, or
compiler test changed. The new internal JSONPathEvaluator consumes the immutable
compiler plan and returns a complete ordered list of JSONPathMatch values with
typed JSONLocationComponent locations and RFC 9535 normalized path spellings.

### Semantics and owner

Apply selectors in declaration order to each input occurrence, concatenating
the next segment's result without deduplication. Name lookup uses the existing
metered JSONObject.lookup and decoded exact scalar identity. Name/index kinds
stay distinct; an absent selection returns no occurrence, a present null does.
Object wildcard and descendant iteration choose deterministic insertion order
(an implementation choice, not a normative object order). Descendant visits
use explicit depth-first frames and apply the entire segment to each visited
node, including its input node, before visiting children. Arrays are visited
in ascending order. Slice arithmetic uses signed Int64, I-JSON-range admitted
selector integers, clipped bounds, an omitted negative-end sentinel distinct
from explicit -1, zero-step empty selection and an early stop before an
out-of-range step addition. Runtime indices convert to Int only after admission
into the actual array range. No filter evaluation or regex behavior is added.

Every occurrence carries its source-relative typed path and bounded normalized
UTF-8 spelling. Canonical brackets, single quotes for object keys, nonnegative
decimal indices, required short control escapes, lower-case hex for other C0
controls, and escaped apostrophe/backslash are emitted directly. Other UTF-8
bytes are unchanged; there is no Unicode normalization. A normalized path can
be recompiled and resolve the same source location. These are source-relative
locations, not globally unique or mutable node handles.

### Proposed resource mapping

Use one noncopyable JSONWorkMeter in core domain per evaluation invocation.
Readmit the compiled plan (root/segment frame weights, selector node weights,
decoded names and their aggregate/key capacities) under the execution limits,
including compiledPlanBytes. Source lexeme inputBytes/numberTokenBytes bounds
remain compilation-time obligations, not reconstructed query text in evaluation.
JSONAdmission.value admits the entire original caller-owned root once, even
when selection is empty. The immutable input payload is aliased, not copied
into a new JSON graph. The aggregate workUnits meter includes all root admission,
core lookup and query work; evaluationWorkUnits is the additional quota for
query-owned plan traversal, selector execution, path construction and output
loops, not a second ledger or a duplicate charge for core lookup. Logical
retention includes simultaneously live input/output occurrence lists,
descendant frame/node ownership, every location slot, conservative decoded-key
alias bytes, path byte buffers, and final match slots and path strings.
A fixed 24-byte scratch reservation bounds machine-index decimal conversion.
Path component count, normalized spelling bytes and string bytes use
pointerTokens, pointerBytes and stringBytes respectively, including paths of
visited descendants. evaluationFrames bounds live descendant frames.
outputBytes charges the total normalized path UTF-8 bytes for emitted
occurrences, not serialized JSON value bytes. No allocator/RSS bound or JSON
serialization charge is inferred. Retirement refunds only logical live bytes.
No partial successful report on resource refusal or cancellation; independent
evaluations share only the immutable plan. Additional inner cancellation
rendezvous, focused sanitizer filters and independent complexity/CTS review
remain Q03 obligations.

### Executed focused evidence

In the existing temporary minimal Swift 6.2.1 Linux x86_64 package (language
mode 6, local tools-version 6.2 manifest), the actual JSON core Git subtree
`80f447ee89c0d323fe15ffcb10c5a4b62bccc8f7` and Q01.1 compiler/test blob
identities were reverified. The new locally tested blobs are:
- Sources/JSONPath/JSONPathEvaluator.swift:
  `17035500a4ec308c9429f6d2df3d1090baa83dd1`
- Tests/JSONPathTests/JSONPathEvaluatorTests.swift:
  `dda33fedadbe621291a271c3a999ddf4cd34f24b`

Actual `swift test --jobs 2` returned exit 0: **17/17 Swift Testing functions
passed (8 existing compiler + 9 evaluator), 2 suites**. Debug log SHA-256:
`d48a13e65379eb0a6957180329252c1299b77df0f51a041540d0db801c86e0c3`.
The nine new functions cover root/null/absence, selector and occurrence order,
descendant application order, 16 slice/index vectors plus empty array controls,
canonical escape byte identity/round trips, single root admission and inclusive
quotas, tighter plan/path/frame limits, duplicate amplification refusal and
pre-cancelled/concurrent independent evaluations (four successes, four refusals).
Two optimized build attempts reached the local time bound; first compiled
JSON, JSONPath and tests but did not complete executable test execution,
second terminated with timeout exit 124. Optimized test execution NOT_RUN.
Neither this older compiler nor the isolated manifest is a supported full-root
release qualification. Actual Swift 6.4+ Native/Linux/WASI and sanitizer
results remain open; no RFC CTS conformance claim.

Increase only the three root JSONPathTests inventories from 8 to 17.
Native total expectation 1111, portable 1095, WASI 1007, parameterized
invocations unchanged. Regenerate CLI identity with the original generator;
local check passes, new digest
`sha256:c3d254ede3c1a861b1f4afd70e6656a7c5ba4ffd48bb1e00b3b4e62fcee5be28`.
Preserve every existing test and coverage module. No merge, release or SDK pin
change. Q02 filters/function typing/I-Regexp, Q03 independent conformance
and API admission, D01/D02 and the release gates remain open.

## Q02.1 — typed filter development candidate (2026-12-09)

**DEVELOPMENT_CANDIDATE / FOCUSED_DEBUG_AND_RELEASE_PASS / FULL_QUALIFICATION_OPEN.**
Base Q01.2 PR #112, commit `87a893cf088d2ce6044f9d2efdd6ff6cad49eab1`, tree
`70e86fcaa8a0a9494a092859b34a5694f8af9c95`. No public product or API promotion.

### Filter contract

RFC 9535 sections 2.3.5 and 2.4: compile logical expressions with precedence
NOT, AND, OR; preserve grouping and short-circuit evaluation. Query atoms
are distinct from ValueType operands. Existence tests select any nonempty
nodelist, not JSON truthiness. A comparison or length argument admits a
query as a value only when syntactically singular. Internal Optional.none
denotes Nothing and JSON.null remains a JSON value. Compare exact numbers
and deep values with the existing metered core comparison. Strings compare
by Unicode scalar order (valid UTF-8 byte order), with no normalization.
Equal Nothing values compare equal; other ordering is defined from equality
and less-than, without cross-kind coercion. Filter candidates are children
of arrays or objects; primitives have none. Root always binds to the outer
source document; current binds to the candidate child. Existing selector
order, duplicate occurrence and normalized result path semantics remain.

Three standard functions in this slice: length for scalar-counted text,
arrays and objects (other values yield Nothing); count for a nodelist,
including duplicate occurrences; value yields a single selected value or
Nothing on empty/multiple occurrences. Reject ill-typed operands before
evaluation. General non-filter embedded queries reuse the existing segment
engine, including descendants, selectors and slices. The old explicit
unimplemented-filter test now witnesses refusal of a nested filter; new
positive tests replace that former development limitation. Nested filters
and match/search explicitly refuse; the latter need the independent RFC
9485 dialect contract. Logical chains use flat operand arrays. A temporary
hard bound of 32 syntactic grouping/function levels protects recursive
development code; a lower caller evaluationFrames ceiling also applies.
This bound and recursive stack behavior need Q03 review; do not claim all
valid RFC queries are admitted. Unknown function names and type-invalid
expressions are refused. No arbitrary extension functions or regex fallback.

### Resource ownership

Use one existing noncopyable JSONWorkMeter per operation. The compiler shares
the segment grammar and quoted-byte decoder (keyBytes versus stringBytes).
Use the exact JSONNumber parser on the same meter; reserve twice the token
length in compiledPlanBytes before numeric admission, covering lexeme and
coefficient. Re-admit immutable predicate/operand/query nodes, literal
payloads and their capacities in evaluation. All literal value nodes are
charged separately from the once-admitted source document. Derived counts
and lengths use bounded integer scratch and enforce numeric capacities.
Predicate/operand/descendant frames share one active frame counter and one
retention ledger; no separate nested-query meter. Embedded queries use
bounded relative scratch paths and retire all occurrence slots/path storage
before returning a count or borrowed value. Only final external paths count
toward outputBytes; total work and retention cover internal paths too.
Resource failures/cancellation propagate rather than being false, Nothing,
or a truncated match list. Q03 must independently review complexity,
accounting, cancellation inside active evaluation, and focused sanitizer
coverage.

### Actual executed evidence

Downloaded #112's successful native-archive-pr artifact 16309381677, ZIP
SHA-256 `25543ef0bfb616ad1a36bc95f62dc25e854a19c3c09994b7fdc9d50bac75514f`.
All 1586 manifest entries verified; reconstructed Git tree exactly equals
the Q01.2 base and JSON core tree `80f447ee89c0d323fe15ffcb10c5a4b62bccc8f7`.
In the temporary minimal Swift 6.2.1 Linux x86_64 package (language mode 6,
local tools-version 6.2 manifest), compile and execute the actual JSON
and JSONPath sources. Both configurations completed:
- Debug `swift test --jobs 4`, followed by `swift test --skip-build --jobs 4`:
  27/27 Swift Testing functions, three suites; final execution exit 0.
  Replay log SHA-256 `463c66253f024ffff0e513ab9094f3444a010fb2b267eef58e21facd2eabbce0`.
- Release `timeout 38s swift test -c release --jobs 4`: 27/27 functions,
  three suites, exit 0. Log SHA-256
  `52de1fe26963fd5e5598f6117e3f92a24a09be0e23e2d8df5e00c6faff3e856f`.

Seventeen existing test functions (one renamed with the explicit nested-filter
refusal) and ten new functions cover presence, root binding/precedence,
Nothing/null and exact structural/numeric/scalar comparison, length/count/value,
ill-typed grammar, explicit remaining feature refusals, cumulative limits,
literal and derived numeric re-admission, shared frame budget, short circuit,
flat-chain and nesting boundaries, cancellation and concurrent independent
evaluations. No supported-host, full-root, sanitizer or external CTS pass
inferred from this focused older-toolchain run. No existing JSON core,
manifest, existing evaluator test, product, or dependency changed.

### Q01 graph gate correction

Historical #112 Native 48349139627 and Linux 48349139308 failed in the
core execution lanes at swift package dump-package (process exit 0, qualification
contract refusal); safety, source preflight, composition and scoped archive
execution passed. Native artifact 16307578780 ZIP digest
`61248d041deca51aabcd9faeaadabb583251019d308413d4a02725621c3dc18c`;
verified command-03 log digest
`61361cb201529731860db193a672a09057289ad91969f12e7ec663eb4b28857a`.
The actual CI synthetic merge `dbd08d75d34577b87f0b8c8a45516ee33a3ec106`
has the exact base tree. The old exact target-set check omitted the two
internal Q01 targets. Correct only that enumeration and require JSONPath
regular target with JSON-only dependency, JSONPathTests test target with
JSONPath and JSON dependencies. The thirteen public product gate, no root
dependencies, toolchain/platforms and existing edge checks remain intact.
Historical verified dump replay: original check false, corrected check true.
Six negative controls all refused: missing target, unexpected target, public
product promotion, extra dependency, wrong test edge, wrong target type.
This is offline replay, not a new successful hosted native run.

Reconcile only JSONPathTests root function counts 17 to 27 on native,
portable and WASI (1121, 1105, 1017 total expectations). Parameterized and
shared-state inventories unchanged; focused TSan inclusion remains Q03 work.
Unchanged original CLI identity generator verified digest
`sha256:b815f1f2f8616692fb7dde52b7833bd41f02e9c8b80e99106f2033b2ccdd47c5`.
Python qualification harness 36/36 passed; Git-free public inventory check
1588 files, 49 finite metrics, PASS (reachable history NOT_RUN). All eight
modified/new code and metadata blobs match local checked bytes. Hosted
Swift 6.4+ qualification and all remaining Q02/Q03/D/R gates stay open.
No merge, tag, release, branch-protection change or MCP pin change.

## Q02.2 — nested filters and lexical current-node binding (2026-12-09)

**DEVELOPMENT_CANDIDATE / FOCUSED_DEBUG_AND_RELEASE_PASS / FULL_QUALIFICATION_OPEN.**
Base Q02.1 PR #113, commit `5c15b9696e5af283a1fb05ccd90f49ae2cbee629`, tree
`33d57b76efa7147b02f416b1b9d63eb0800c1490`. Supersedes only the nested-filter refusal in Q02.1;
no public product or API promotion.

### Semantic and resource contract

RFC 9535 section 2.3.5.1: @ refers to the current node of the directly
enclosing filter; no syntax accesses an outer filter's current node. Root $
always refers to the original source document. The compiler now admits nested
filter selectors through its existing grammar, retaining the non-singular
classification of a query containing a filter. The evaluator's existing
explicit current/root arguments implement lexical binding: each candidate
shadows the outer current node during its predicate; subsequent siblings and
outer predicate clauses use their own original binding. Absolute embedded
queries retain the document root at every depth. Preserve occurrence order,
duplicates, Nothing/null, exact comparison, and length/count/value behavior.
No new AST or evaluator, second meter, core change, or dependency.

Every filter scope now enters the existing compiler nesting budget together
with grouping/function scopes. The temporary combined maximum is 32,
including the outermost filter (previously the cap counted only grouping and
function recursion); lower caller evaluationFrames limits also apply.
This is a deliberate internal development admission limit, not a normative
RFC restriction; stack/complexity policy remains subject to Q03 review.
Remove the obsolete unsupportedFilter reason. match/search remain explicit
unsupportedFunction refusals, including inside nested filters.

Every embedded query now also owns a logical active frame during recursive
plan readmission and during evaluation through result-list retirement.
The same active frame counter bounds predicates, operands, embedded queries,
and descendant frames together. All share the single existing cumulative work
and retention meter. Root admission remains once per outer evaluation, with
literal nodes separately admitted, no independent nested admission. Internal
paths are scratch; only final emitted normalized paths charge outputBytes.
Terminal resource and cancellation errors propagate. No partial success.
Active cancellation rendezvous and focused sanitizers remain Q03 obligations.

### Executed focused evidence

Reused the retained Q02.1 Git-free source extraction and minimal exact-core
Swift package from the previous checkpoint. Verified all local base entries
against the exact Git tree, substituting only the independently verified
remote architecture-document blob cc958ce45c7e9f37b716c2d84d262b900928945c
(the local copy still contained the earlier record). With that substitution,
1588 entries reconstruct `33d57b76efa7147b02f416b1b9d63eb0800c1490`; the JSON core subtree matches
`80f447ee89c0d323fe15ffcb10c5a4b62bccc8f7` exactly.
No whole-root supported-host build claim follows.

- Linux x86_64 Swift 6.2.1, language mode 6, minimal tools-version 6.2
  package with actual JSON/JSONPath sources. Debug build log reports 35/35;
  initial wrapper returned nonzero despite passing tests; independent
  `swift test --skip-build --jobs 4` exit 0, 35/35 in four suites.
  Replay log SHA-256 `b080d963c38e9f196e4618e9ab3bcbaddde6fb51746f0a3d8e843210a91f5270`.
- `timeout 35s swift test -c release --jobs 4` exit 0, 35/35 in four suites.
  Log SHA-256 `093b54fe3143e31c3b76f798632d91278cd0bfa17cbe54e33124b999553dd07f`.
- Eight new test functions plus replacement of the prior explicit nested
  refusal by an exact lexical-plan positive and malformed-query negative
  test. Existing 26 other functions unchanged. Tests cover two and three
  lexical scopes with contrasting outer/inner/root values; absolute sibling
  queries; count/value and repeated selectors; nested descendant and object
  insertion order; invalid/ill-typed grammar; remaining regex refusals;
  inclusive combined 32/33-level boundary and caller cap; exact cumulative
  six-metric boundaries, 11 root plus 3 literal nodes, shared live frames
  (4 succeeds, 3 fails; empty-root admission succeeds at 4 but active
  descendant/filter traversal fails); pre-cancelled invocation and eight
  concurrent independent outcomes. No active mid-evaluation cancellation
  or sanitizer claim.
- Git-free `python3 -B Scripts/ci.py --lane source-preflight` exit 0,
  4/4 commands, unchanged inputs: 1589 files, 49 finite metrics,
  36/36 harness tests, 19/19 event receipts. This local preflight used the
  earlier architecture-document copy, not the final appended remote record.
  Reachable history not checked in Git-free checkout. CLI source identity
  generated by unchanged generator:
  `sha256:91a8b11048118049c00cf908fe6d44da77392fba6223e71b038d35e162e7be08`.
  Source-derived JSONPathTests 27 to 35 (Native 1129, Linux 1113, WASI 1025).
  All six code and metadata blobs match local checked bytes. Hosted #113
  remains queued/running at checkpoint; full Swift 6.4+ qualification,
  independent CTS, sanitizer, and public admission stay open.

Next Q02.3 checked I-Regexp integration with match/search, then Q03.
No changes to package manifest, product graph, existing core, regex engine,
or other tests. No merge, branch-rule change, tag, release or SDK pin change.

## Q02.3 — checked I-Regexp integration and logical functions (2026-12-09)

**DEVELOPMENT_CANDIDATE / FOCUSED_DEBUG_AND_RELEASE_PASS / FULL_QUALIFICATION_OPEN.**
Base Q02.2 PR #114, commit `2a03e6130f7d0067058091a35cbaf0d13051eca2`, tree
`77217704fb7dc2224154b76db7443cec8b316979`. Supersedes only the match/search development refusal.
The complete code/metadata tree with the previous exact architecture record
is `3076d4b9d40d65fbfcb26e3502e963fd60d90aeb`. No public product or API promotion.

### Dialect and function contract

[RFC 9485](https://www.rfc-editor.org/rfc/rfc9485.html) sections 3–4
and [RFC 9535](https://www.rfc-editor.org/rfc/rfc9535.html) sections 2.4.3,
2.4.6 and 2.4.7 govern this candidate. Extend the existing explicit-stack
RegexParser with a checking I-Regexp mode, use the same emitter, immutable
RegexProgram, and bounded RegexVM. The existing ECMAScript compile/search
entry points keep their original dialect and search default. No Foundation
or second interpreter, no public API or generated Unicode table change.

I-Regexp checks the limited escapes and case-sensitive category names,
plain noncapturing grouping, alternatives, quantifiers (including counted
repetition), class boundary hyphens, range endpoints and nonempty classes.
Reject foreign captures/backreferences/assertions, group extensions, lazy
quantifiers, multicharacter escapes, blocks and property aliases. Raw caret
and dollar are literals outside classes. The dot uses a negated CR/LF class
rather than the ECMAScript four-line-terminator instruction. All 36 category
spellings and complements use the existing pinned Unicode 13.0.0 scalar
tables. This is not a claim that every newer Unicode-version assignment is
covered. Independent grammar/Unicode-version and semantic audit remain Q03.

Full match begins only at subject offset zero; a partial top-level goal
retries remaining alternatives and succeeds only at the end of the subject.
Substring search retains the original candidate traversal including empty
matches. No change to prior ECMAScript assertions or capture semantics.

JSONPath match/search take two ValueType arguments, including singular
queries and value-function results. Their result is LogicalType, not a JSON
boolean; reject use in comparisons, ValueType/NodesType argument positions
and non-singular coercions. Non-string or Nothing arguments and invalid
I-Regexp syntax yield logical false. Valid literal and dynamic patterns use
the same runtime path; no eager invalid-literal query rejection. The new
logical functions compose with existing nested lexical bindings, negation,
AND/OR and short circuit. Remove the obsolete unsupportedFunction reason.
Unknown functions and malformed/ill-typed expressions remain syntax failures.
All five RFC 9535 standard functions now have internal implementation
candidates, not an independent full-conformance claim.

### Resource ownership and dependency graph

Add exactly one internal edge JSONPath -> JSONRegexRuntime; preserve JSON
and all existing JSON Schema edges, thirteen public products and zero
external dependencies. No changes to JSON core or Unicode tables.
For each evaluated string pair compile the pattern on the invocation's
existing JSONWorkMeter, use it for the search, then retire only the additional
logical retained bytes. Invalid syntax also retires its parser scratch;
do not refund work, aggregate pattern bytes or instruction admissions.
No cross-candidate program cache or second ledger. Use the existing per-search
regexSearchWorkUnits policy and cumulative aggregateRegexWorkUnits,
regexCompileWorkUnits, aggregateRegexPatternBytes, regexProgramInstructions,
workUnits and live retention. Budget or cancellation errors propagate,
including through negation; never convert them to logical false. The existing
VM is a metered backtracking engine, not a claim of linear-time matching.
Repeated literal compilation is an intentional first-candidate cost;
any future sharing/cache requires independent resource and identity review.

### Executed focused evidence

Reused the retained Q02.2 Git-free extraction. With the verified remote
architecture-record blob 853703093ca10cfe1826dda9db40a2f47403d403 substituted
for the older local copy, all 1589 base entries reconstruct exactly
`77217704fb7dc2224154b76db7443cec8b316979`. The actual JSON core subtree
`80f447ee89c0d323fe15ffcb10c5a4b62bccc8f7` is unchanged.

Local minimal Swift 6.2.1 Linux x86_64 package, language mode 6 and
tools-version 6.2, actual JSON/JSONPath/JSONRegexRuntime and their two test
targets. Both final configurations executed 63/63 test functions:
43 JSONPath (35 prior, 8 new), 20 regex runtime (16 prior, 4 new),
five Swift Testing suites. Includes the existing independent differential
fixture: 442 patterns, 31,824 subject expectations per configuration, and
all prior regex budget, cancellation, capture and assertion witnesses.
No full JSONSchema target or supported Swift 6.4+ root build is inferred.

- Initial Debug/Release runs 61/61, then add direct checking-parser and
  active I-Regexp cancellation tests. Final Debug build log 63/63; initial
  wrapper nonzero despite passing tests. Independent `swift test --skip-build
  --jobs 4` exit 0, 63/63, log SHA-256
  `2797bbb2c79908c5e8b17a232232ace770eb32d8d4c174f187b58b6a027fba55`.
- `timeout 38s swift test -c release --jobs 4` exit 0, 63/63,
  log SHA-256 `b4c14ec6c4703def21b3097e0452733fc8f5f7e76e0a139f3a385619c6e2c3fd`.
- New tests cover full-match vs search, alternate retry, empty matches,
  quantified groups, scalar identity, CR/LF versus U+2028/U+2029,
  class boundaries/ranges, 36 categories with 144 positive/negative
  membership/complement assertions, 43 foreign/malformed patterns checked
  both at parser and JSONPath result boundaries, typed/nested/dynamic
  arguments, cumulative and per-search budget refusal, live retention
  retirement after valid and invalid patterns, zero capture budget,
  concurrent independent evaluations and pre-cancelled invocation.
  Direct I-Regexp checkpoint cancellation observes over 1024 charged
  search units before propagating CancellationError; a full JSONPath
  mid-operation rendezvous remains Q03. Existing two explicit regex
  refusal witnesses replaced by positive and type-invalid cases, existing
  function counts otherwise preserved; old regex tests unchanged.
- Source preflight `python3 -B Scripts/ci.py --lane source-preflight` exit 0:
  4/4 commands, 1591 files/49 finite metrics, 36 harness functions,
  19 event checks, unchanged inputs. Git-free local copy still has older
  architecture record, reachable history NOT_RUN; all 14 modified/new
  code/test/metadata blobs match the checked tree exactly.
- Exact historical Q01.2 dump-package log SHA-256
  `61361cb201529731860db193a672a09057289ad91969f12e7ec663eb4b28857a`.
  Synthetic replay adds only the new manifest edge on that verified dump.
  Updated exact target gate accepts this replay and refuses six negative
  mutations (removed/new unauthorized edge, premature public product,
  core contamination, removed schema edge, missing test target).
  This is a gate-policy replay, not an actual Swift 6.4 dump or CI pass.

Reconcile only JSONPathTests 35 to 43 and JSONRegexRuntimeTests 16 to 20
in the three root inventories (Native 1141, Linux 1125, WASI 1037).
Parameter cases and shared-state/QA inventory remain unchanged. The existing
CLI identity generator yields and verifies
`sha256:44087be2106eeafbaac949e4aff0945ccc0be2f5c34deb322678258b559a27cf`.
Q03 independent CTS, resource/stack/dialect audit, dedicated sanitizers,
supported-host Native/Linux/WASI and API admission remain open.
D01/D02 and release gates remain separate. No merge, ruleset change,
tag, release or SDK pin change.

## Q03.1 — independent RFC CTS, grammar correction and cancellation witness (2026-12-09)

**DEVELOPMENT_CANDIDATE / PINNED_CTS_753_OF_753_FOCUSED_PASS / PUBLIC_ADMISSION_OPEN.**
Base Q02.3 PR #115, commit `bb24d791fdde09a0ad75bdad26c8ba31e67bbedb`, tree
`88ce9f4f753280c97b0133903fd5e938f7f9088c`. The complete local code/metadata candidate with the prior exact
architecture-record blob is `315b2d6146ee393c4fb649556aacc03e9ec3f182`. No public product or API promotion.

### Independent fixture and oracle

Pin [JSONPath Compliance Test Suite](https://github.com/jsonpath-standard/jsonpath-compliance-test-suite/tree/9c3681e0822c4ac3c806c5c9b07c3737bc7d82be)
revision `9c3681e0822c4ac3c806c5c9b07c3737bc7d82be`. Retain original
cts.json, cts.schema.json, LICENSE and NOTICE byte-for-byte, with BSD-2-Clause
license and Copyright 2020 VMware, Inc. attribution. The original corpus
blob is `ed4f05757b7dba771c6af37ccf2af7b34674ad2e`, 246479 bytes,
SHA-256 `9041d15d892e65c6ded600581abed3c2fa988c3987e4dff91db90e5a2eede858`.
The manifest records all four exact blob and SHA-256 identities, byte counts
and scope. Disable text conversion on the four original files, preserving
including the original CRLF license and notice. No runtime source imported.
The public-check gate verifies original file inventory, hardcoded blob and
revision pins, SHA-256, license and case inventory. Five negative controls
refuse missing notice, modified bytes, wrong revision, changed blob pin and
extra file. The legacy two-suite Qualification executable is unchanged.

All 753 independent cases are executed by JSONPathTests; 270 invalid,
483 evaluation, including nine cases with multiple permitted result orders.
Compare exact JSON values and byte-exact normalized paths in the same paired
variant, preserving order and duplicates. Use the existing exact JSON parser
and immutable engine, offline finite limits. No exclusions, normalization,
sort, skip, expected failure or per-case limits. Distinguish invalid syntax,
valid rejection, mismatch, operational failure and policy refusal; neither
resource failure nor nesting policy counts as an invalid-selector success.

### Baseline and correction

Original Q02.3 production code: 751/753 pass, all 483 evaluations correct,
268/270 invalid rejected. CTS ordinals 599 and 600 (zero based):
`$[?@[ 0 ] == 1]` and `$[?@['a' ] == 1]` incorrectly accepted.
Initial local fixture transport was a checked compact form retaining all
semantic fields and original number lexemes, omitting only name/tags and
insignificant formatting; it was not used for final results. Its Git blob
`fca2fdd1fd974b7207fc12dcb5ed2e416cb1fba7` is not part of this tree.
Baseline log SHA-256
`5f4054892c2aa51806da73538ef225b56a0bde3b15f632c94eb1816df98eb56d`.
The original fixture was reconstructed and its complete blob and SHA-256
verified before the final executions; the remote corpus is the untouched
upstream blob. An initial local NOTICE reconstruction differed and was
corrected with the original base64 bytes before qualification.

RFC 9535 section 2.3.5.2.1: singular-query brackets for name/index selectors
do not permit internal whitespace. A general bracketed selection does.
Preserve the lexical singularity fact during the existing parser's type
classification, with two charged boundary-byte checks for single name/index
brackets. No evaluator or selection semantics change. Preserve intersegment
whitespace, whitespace within quoted names, ordinary selectors, existence,
count and value queries. New focused test covers nine type-invalid forms
and positive general/tight forms. No change to public types, JSON core,
regex engine or package graph.

### Active cancellation and shared ownership

Use an optional package-internal evaluation checkpoint observer, installed
only after successful root and plan admission, on the same invocation meter.
Ordinary evaluation uses nil. The witness cancels a real detached task
during nested predicate/count/search execution, after at least 2048 further
charged work units from the first observed post-admission checkpoint.
Cancellation propagates instead of publishing a match list; a subsequent
invocation with the same plan has identical successful statistics. The
first test compile used an incorrect JSONObject constructor; corrected the
test fixture to the checked member initializer before actual execution.
Add the four existing JSONPath concurrent-plan functions and the new active
cancellation witness to the shared-state sanitizer filter and both exact
shared-state inventories. Uninstrumented focused filter: 5/5, exit 0,
log SHA-256 `a039f9b7bb1f5e848d8faa4656310224a4533cd6c077ecf7a0ad73705662821c`.

### Executed evidence

Local minimal package with actual JSON, JSONPath and JSONRegexRuntime sources
and test targets, Swift 6.2.1 Linux x86_64, language mode 6. Reconstruct the
1591-entry base from the local tree by substituting the verified 11 changed
preimage blobs and the exact prior architecture-record blob
`fd954fe06d8339e0a5deed03dd198885611fb446`, omitting eight new files:
the result equals `88ce9f4f753280c97b0133903fd5e938f7f9088c`. Actual unchanged JSON core subtree
`80f447ee89c0d323fe15ffcb10c5a4b62bccc8f7`. All 19 changed/new files
match locally tested blob identities, including the four exact upstream files.

Against the byte-identical original CTS:
- Debug `swift test --jobs 4`, exit 0, 66/66 functions in five suites:
  46 JSONPath and 20 regex runtime. Log SHA-256
  `f643869daf0782f4fb73a3a6e5bee9ccb25c895ab1154c423cd844214121ad7c`.
- Optimized `swift test -c release --jobs 4`, exit 0, 66/66 in five suites.
  Log SHA-256 `94f290a7232956fa90a68b8119c69a29582f2e63166bd6bc60d67f670aed10f8`.
- Both logs: JSONPATH_CTS total=753 pass=753 invalidAccepted=0
  validRejected=0 mismatch=0 operational=0 policy=0 invalid=270
  evaluated=483 alternatives=9. All previous 63 test functions retained,
  including the existing 31824 legacy regex subject expectations per build.
- Focused ASan attempt: `timeout 32s swift test -c release --sanitize address
  --scratch-path /tmp/q03-asan-build --jobs 4 --filter
  'independentJSONPathComplianceCTS|singularBracketGrammarIsNarrowerThanGeneralQueryGrammar|pathActiveNestedEvaluationCancellationCannotPublish'`.
  Reached local timeout during JSON core compilation, exit 124; no
  instrumented test result. TSan and supported-host native/portable/WASI
  remain open; the shared-state filter pass is uninstrumented.

Git-free source preflight `python3 -B Scripts/ci.py --lane source-preflight`
final exit 0, 4/4 commands; 1599 files, 49 finite metrics, 37 harness tests,
19 event checks, unchanged inputs. Initial preflight correctly refused the
stale exact expectation of 36 Python harness tests even though process exit
was zero; reconciled the positive expectation to 37 and the stale negative
control to 36. Local preflight retained the older architecture document
copy; reachable Git history not checked. Generated CLI identity
`sha256:daa42293ae5a3f11d248217efb28119995eef0b71c9f4629d051dc9d5548d55b`
regenerated and checked. Root inventory expectations 1144/1128/1040
(Native/Linux/WASI), JSONPathTests 46, and +5 shared-state tests in both
native and portable inventories. No parameter count change.

### Remaining Q03 gates and proposed public surface (not admitted)

A full pass of the pinned suite is strong independent evidence for the
covered grammar, evaluation and normalized-path semantics, not proof of
every possible query or full I-Regexp conformance. Q03.2 must independently
audit recursion/stack bounds, logical retention and complexity (including
amplification, regex costs and cancellation), Unicode 13.0.0 category coverage,
and the complete RFC 9485 grammar. Run supported Swift 6.4+ whole-root native,
Linux, WASI and sanitizer lanes, including legacy JSON Schema, on the exact
candidate. Do not waive missing evidence.

Proposed opt-in product JSONPath, subject to API review: a public immutable
Sendable compiled-plan facade (no internal AST or meter exposure), a compiler
accepting query text and finite JSONLimits, and an evaluator consuming the
immutable JSON root and plan with per-invocation limits. Return ordered
immutable matches with JSON value, typed location and normalized path,
plus JSONOperationReport statistics. Preserve typed syntax vs operational
failures, Nothing semantics and stable resource-policy documentation.
No public checkpoint observer or arbitrary extension hooks. Public API name,
error taxonomy, availability, direct external consumer, DocC, graph/coverage
and ABI/source compatibility review remain admission decisions, not this PR.
Detailed Diagnostics D01/D02 and release gates remain separate. No merge,
tag, release, branch-rule change or SDK pin change.

## Q03.2 — independent I-Regexp and bounded-resource review (2026-12-09)

**DEVELOPMENT_CANDIDATE / FOCUSED_AUDIT_PASS / SUPPORTED_HOST_ADMISSION_OPEN.**
Base Q03.1 PR #116, commit `76d665d768228af9f5069dfa313192a130e8d035`, tree
`bd3d33eaa1670a5ee33ed2358c675e4229efbfb3`. Locally checked candidate with prior exact architecture
record `a886a45c39c627209868d5ca351d80dc29c7eab0`. All Sources bytes, Package.swift, public product
graph, CLI identity and original CTS unchanged. This wave changes qualification
only; no production defect requiring a patch was observed in the tested scope.

### Complexity and ownership review

JSONPath compiler recursion follows bounded grammar scopes, not document
size. The compiler-only immutable plan constructor and combined 32-scope
policy bound nested filter/group/function compilation. Logical chains and
segments are arrays, not recursive left-deep expression chains. The evaluator
recursively admits and executes predicate/operand/query structure; active
frames include embedded queries, and descendant traversal itself uses an
explicit stack. JSON root admission, regex grammar/emission/VM, and core deep
equality use explicit stacks. Retain the temporary 32-scope policy until
supported-host and WASI stack evidence exists. Logical frames are not a
measurement or proof of native stack bytes. The mixed NOT/AND group witness
uses 32 grammar scopes and 64 active logical admission/evaluation frames:
31/32 compiler boundary and 63/64 evaluator boundary independently tested,
with a 33-scope syntax-policy refusal. The prior 32-level nested-filter
witness remains. No unrestricted host-recursion claim.

Each selector occurrence owns its logical node, path components and UTF-8
normalized path. Descendant frames keep ancestor paths live. Old/new
frontiers coexist during a segment. Output matches charge final string and
node storage before transfer; caller-owned immutable JSON values remain
aliases, not duplicated payload graphs. Component count, pointer/string
capacities, total work, evaluation work, plan bytes, logical retention and
output bytes are checked. Node-weight arithmetic sums admitted live charges
bounded by the finite retainedBytes ceiling; signed selector values remain
inside the compiler's I-JSON range, runtime Int conversion follows actual
array admission. Runtime path limits also cover internal scratch paths even
when no result is emitted. Embedded existence/count/value currently
materialize complete bounded intermediate lists. Do not equate root nodes
with result cardinality; repeated selectors amplify occurrences. Failure
cannot yield a truncated successful nodelist.

Four new resource witnesses execute the following exact source-bound
observations in both local configurations (logical accounting, not RSS,
wall time, throughput, or universal complexity bound):

| Array chain depth | Evaluation work | Peak logical bytes | Output path bytes | No-match evaluation work |
|---:|---:|---:|---:|---:|
| 32 | 6072 | 22824 | 1616 | 2255 |
| 64 | 23400 | 84424 | 6304 | 8591 |
| 128 | 91848 | 324360 | 24896 | 33551 |
| 256 | 363912 | 1271176 | 98944 | 132623 |

The chain example is quadratic in depth because each occurrence copies
its source-relative path; simultaneous ancestor paths and output storage
are charged. Even an empty descendant result uses work and scratch paths.
At depth 256 the full 257-node traversal requires 257 live descendant
frames; 256 refuses. 255 pointer tokens and 255 container depth also refuse.

| Duplicate segment count | Occurrences | Evaluation work | Peak logical bytes | Output path bytes |
|---:|---:|---:|---:|---:|
| 4 | 16 | 739 | 2823 | 208 |
| 8 | 256 | 22819 | 69287 | 6400 |
| 12 | 4096 | 544819 | 1565671 | 151552 |

Repeated two-way selectors exhibit exponential occurrence growth, with
exactly depth+1 admitted root nodes. Five measured ceilings are checked
at the exact successful value and one less for each of the three scales.
No deduplication to conceal amplification. A negated adversarial regex
first selects one inexpensive candidate and then exceeds the per-search
work ceiling on the next; the whole evaluation throws. Separate repeated
search test checks inclusive aggregate regex work and independent reuse.
Runtime backtracking is not linear-time; valid but costly patterns may
refuse within finite policy. The direct nullable huge-count witness also
refuses by search-work limit rather than attempting an unbounded repetition
or publishing false. Regex program/scratch retirement does not refund
cumulative work; the independent finite-language witness verifies zero
remaining retained and regex-state bytes after each normal result.
Possible future optimization of path storage and existence short-circuiting
is separate from this qualification and may change measured statistics;
do not change semantic or accounting contracts silently.

### Independent RFC 9485 checks

Review RFC 9485 sections 3–4 against the existing explicit grammar, emitter
and VM, including raw Unicode scalars, limited escapes, class boundary
hyphens, category/negation, ordered ranges and counted repetition. Three
new functions provide independent bounded oracles:
- Class grammar reachability over all length 0..3 sequences of eleven
  explicit token kinds: 1464 cases, 764 accepted and 700 refused. Includes
  category atoms, raw/escaped hyphen, caret, range endpoints and foreign
  syntax. Oracle recognizes production boundaries, not runtime parser steps.
- Finite languages via set concatenation/union/repetition, independent of
  parsing and backtracking. 165 pattern constructions x all 31 binary
  strings of length 0..4 x whole/search = 10230 comparisons. Includes
  nullable groups, empty alternatives, quantified groups, and contexts with
  prefix/suffix. Normal return releases regex-local logical live bytes.
- All 128 ASCII scalars in raw and escape positions, eight non-ASCII
  scalar boundary probes including noncharacters, seventeen valid/invalid
  counted-repeat patterns including numbers beyond UInt64, and the huge
  mandatory nullable repetition resource refusal. Initial test-only
  dynamic Swift Testing comment arguments failed compilation; corrected
  them to interpolated comments. No production change.

Unicode 13.0.0 category reference independently obtained from
`unicode-org/unicodetools` commit
`dab2709cbea876ec702b6cb150921e8e611e4891`,
`unicodetools/data/ucd/13.0.0-Update/extracted/DerivedGeneralCategory.txt`,
Git blob `3e82c7fc532b6139aca6edb950bb319abf4042e0`.
259503 original bytes, SHA-256
`4502f0969e4e6558c4b4c6ca4c23dad70b863d61dd3d5eed1a62a6c3c99fd570`,
exactly the existing official UCD file pin in UnicodeProvenance.json.
The direct official archive download was unavailable; the byte-identical
mirror was verified before use. Independent connector-side byte hashing,
reference category extraction, scalar clipping (exclude D800..DFFF) and
merged interval comparison against the exact runtime table blob
`b766042e9ac13937aa838816c1d3f685bfd3d867` matched all 36 RFC categories
over the complete scalar domain of 1112064 values. The 29 leaf categories
cover that domain; 6022 merged intervals across all 36 categories.
Canonical reference is 100227 ASCII bytes, ordered category then merged
interval with six lowercase hex digits per endpoint:
`0de568b5fe0b15cf4e8b01cd2ae62498b7bc1da26c5e76b30abdfcfee7b4716f`
(SHA-256).

New independent Python verifier checks this exact reference digest,
interval counts, sorted runtime ranges, version, original provenance pin
and full scalar membership in offline public-check. Optional --ucd with
the exact original file replays extraction; original UCD not newly
vendored. Local Python pass used the verified reference digest rather
than the optional original-file replay; the full reference comparison
was executed independently via the connector above. Five negative
controls reject changed category alias, interval, version, provenance
and incorrect original UCD bytes. No change to existing Unicode data,
license or generator. Unicode 13 remains a deliberately fixed version,
not a claim of latest Unicode assignments. Finite oracles are not an
exhaustive proof of all I-Regexp strings or subjects.

### Executed qualification

Local Git-free base with 1599 entries reconstructed the exact base Git
tree by substituting the verified remote architecture-record blob
`20eebda7530780d8e33ab7f107892bf5f2d160f3` for the older local copy.
All seven changed/new qualification blobs match the local checked bytes;
production Sources subtree and manifest are unchanged. Actual local
Swift 6.2.1 Linux x86_64 minimal package (language mode 6) with JSON,
JSONPath and JSONRegexRuntime:
- Debug `swift test --skip-build --jobs 4`, exit 0, 73/73 in five suites.
  Log SHA-256 `55779a9b7ee5d287f99e05c64c6714e36357c1cb0a9c3130b6f6fea6c2b307c7`.
- Optimized `swift test -c release --jobs 4`, exit 0, 73/73 in five suites.
  Log SHA-256 `934f0ab6f43e2e3fdca34d61284af0cc94610faa5c0d52c7b7a6426e97b81ba8`.
- 50 JSONPath + 23 regex functions (seven additions), all prior 66
  functions retained, CTS 753/753 in each config, zero refusals/mismatches/
  operational or policy exceptions, prior 31824 legacy regex subject
  expectations per configuration, 1464 class and 10230 language comparisons
  in each configuration. Focused earlier Debug build wrappers reported
  nonzero despite passing logs; separate actual final skip-build run
  returned exit 0. Depth/amplification statistics identical in both builds.
- Source preflight 4/4 commands, 1602 files, 49 finite metrics, 38 Python
  harness tests, 19 event checks, unchanged local inputs. Git-free
  local record still the older architecture document; history NOT_RUN.
  CLI identity check passes unchanged. New root inventory expectations
  1151/1135/1047 Native/Linux/WASI; parameter and shared-state inventories
  unchanged. No supported-host CI pass inferred.
- Focused ASan attempt using existing isolated scratch build and
  `timeout 34s swift test -c release --sanitize address --scratch-path /tmp/q03-asan-build --jobs 4 --filter ...`
  reached timeout exit 124 after JSON and during regex compilation.
  No instrumented test result; log SHA-256
  `ad37437f91c46d128e993decb079c7f1b5875afdb9f9017badb87597af58e9d2`.
  TSan, full Swift 6.4+ Native/Linux/WASI, legacy schema and supported-host
  stack/platform qualification remain open. At checkpoint #115 and #116
  Native queued and Linux running. No merge, branch rules, tag, release,
  SDK pin or public API promotion.

Q03.2 local reviewed scope now has executable retained witnesses and an
offline Unicode data gate. Q03.3 may prepare the proposed public facade
and independent consumer as a development candidate, but public/release
admission remains held until supported-host/sanitizer and stack review
requirements are fulfilled. D01/D02 and release gates remain separate.

## Q03.3 — opaque public API and independent consumer (2026-12-09)

**DEVELOPMENT_PUBLIC_API_CANDIDATE / FOCUSED_QUALIFICATION_PASS / RELEASE_ADMISSION_HOLD.**
Base Q03.2 PR #117, commit `c2da0eaffca0ec3049517c6d3e55561c3a77f276`, tree
`ccb662ccc1448be533fcdf97b48c4b1f74294157`. Exact locally checked candidate with the prior remote
architecture-record blob: `df6c80215a676c7937ec94ac2f1633bb86deda7d`. The 1.10.0 release and its
published product inventory remain unchanged.

### API and ownership

Add the opt-in JSONPath library product to development Package.swift:
thirteen libraries plus swift-json, fourteen DocC catalogs including the
shared non-product JSONDSLCore. JSONPath depends on JSON and the existing
private JSONRegexRuntime. No additional runtime dependency, core re-export,
CLI route, or second engine. The reviewed public API comprises five principal
types (plus nested Reason) and 22 authored public declarations:

- CompiledJSONPath is opaque, immutable, Sendable, with no public initializer
  or AST storage access.
- JSONPathCompiler and JSONPathEvaluator have immutable JSONLimits and
  independent finite per-invocation ledgers. compile/evaluate return the plan
  or complete ordered occurrences; compileWithReport/evaluateWithReport
  return the existing JSONOperationReport and reproducible charged statistics.
- JSONPathMatch exposes read-only exact value, typed root-relative location
  and normalized path. Preserve duplicates, scalar identity, null versus
  absence and normalized-path round trips.
- JSONPathCompilationFailure has stable invalidSyntax, integerOutOfRange,
  nestingLimit reasons and a zero-based UTF-8 byteOffset. The previous internal
  syntax failure name aliases this type. Malformed numeric literal syntax
  from JSONNumber.parse is mapped to the literal's query-relative start;
  operational resource/configuration errors and CancellationError remain
  unchanged. A nesting-policy refusal is not invalid RFC syntax.
  No public observer, AST, Work Meter or regex program.

The existing package-internal compiler/evaluator remain the implementation.
No evaluator algorithm, JSON core or regex-runtime rewrite. Preserve all Q03.2
resource/stack caveats, including the 32 combined grammar-scope policy,
quadratic copied paths in deep chains, potentially exponential occurrence
growth and finite metered regex execution.

### Independent consumer, documentation and permanent gates

Tools/JSONPathQualification is a distinct SwiftPM package importing only
the two selected products, JSON and JSONPath, without testable imports.
Eight named cases per configuration: exact integers beyond Double precision,
occurrences, typed locations and null/absence, reports, typed compilation
errors, independent policy re-admission/refusal, cancellation and concurrent
immutable plan reuse. The Python qualification runner executes both build
configurations, requires all eight case markers in order, extracts actual
compiler symbol graphs and verifies the exact authored inventory and all
documentation/parameter comments. Ten external compiler-negative probes
per configuration check hidden AST/selector/predicate, inaccessible forged
plan and plan storage, immutable match, private observer, no core re-export,
hidden regex and Work Meter. Diagnostic evidence must match the intended
refusal, not merely an unsuccessful command, missing module or compiler crash.
The CI marker gate and Python negative controls reject partial/duplicate
markers and incidental compiler failure.

Reconcile exact product and WASI graph checks, fourteen development DocC
catalogs and website metadata, platform-floor library and ninth consumer
witness, archive consumer with exact-number/duplicate/null witness, developer
documentation and package instructions. Independent qualification is added
to both native and inherited Linux lanes. The existing stable Developer Kit
pin is intentionally unchanged; its 1.11 alignment is R01 work. The original
pinned CTS and all production core/regex bytes remain unchanged.

### Executed focused qualification

All 1602 original source entries verified against the exact base Git tree
by substituting the verified previous architecture document for the older
local copy. Local candidate: 1609 entries, 28 changed/new files excluding
this record; all corresponding Git blob hashes and tree match remote.
Actual Swift 6.2.1 Linux x86_64, language mode 6, isolated package with the
exact JSON, JSONPath and JSONRegexRuntime sources. Temporary local root and
consumer manifests use tools-version 6.2 only; committed manifests retain 6.4.
Initial optimized consumer/qualification invocations reached the local
command timeout; subsequently actual completion and exit status verified.
Three new public tests import JSONPath without testable import. A test-only
portability correction makes the two large-integer expectations explicitly
Int64 rather than platform-sized Int, then reruns both complete focused suites:
- Debug swift test -j 4, exit 0, 76/76 functions in five suites, CTS 753/753;
  final log SHA-256 `2ca779f3ab4b172087d8eb1ea6556566fbe2d33d991030ad58c47b2f549b45ee`.
- Release swift test -c release -j 4, exit 0, 76/76 functions in five suites,
  CTS 753/753; final log SHA-256
  `ecfe194f0724d50587bf0f41863caee2a39168270dbe515a02f0ae5f21227d14`.
  Both CTS runs: invalidAccepted=0 validRejected=0 mismatch=0 operational=0
  policy=0, 270 invalid / 483 evaluations, 9 alternative-order cases.
- Actual independent public runner exit 0, 27 commands on Linux (7 positive,
  20 intended compiler-negative), 8/8 consumer cases in each configuration.
  Marker JSONPATH_PUBLIC_API passed configurations=2 cases=16
  authored_symbols=22 negative_probes=20. Both symbol graphs expose 22
  authored symbols (28 including six synthesized entries), all documented.
  Receipt SHA-256 `b25de6ac5d71b648c02aac41556ddfdb469c625c9f5fe1489aaa34558e36e12f`;
  runner log SHA-256 `c620b3b085d48501122a204ab80cabf1d9cd52109f5267f6f83484ebbfe621d9`.
  Final test-only Int64 correction does not change library/consumer sources.
- Linux docc convert for JSONPath only with warnings-as-errors: exit 0,
  empty diagnostics, generated module and guide pages. This is not the
  complete native DocC catalog qualification.
- Git-free source preflight 4/4 commands, 1609 files, 49 finite metrics,
  39 Python harness tests, 19 event checks, unchanged local inputs. Log
  SHA-256 `5dbccd9452c57b6aa70199fa05b845868df5129fc9d740b5dde2cc1131fa22db`.
  It preceded the test-only Int64 correction, with older architecture-record
  content, and did not verify Git history.
- 22 documentation-site tests, four archive synthetic-harness tests and
  23 existing Developer Kit tests passed; kit validation passed. These
  do not prove actual new archive consumer or platform-floor execution.
- Expected full root inventory Native/Linux/WASI = 1154/1138/1050.
  JSONPath 53 functions, regex 23, parameter counts unchanged; shared
  JSONPath functions increase 5 to 6. Generated CLI identity regenerated:
  `sha256:e30a3ea06bf2fe9ef3175ec10ceddaa2bb516413ff9c2f78aa2139c43a025592`.

Supported Swift 6.4+ whole-root Native/Linux/WASI, platform-floor builds,
full native DocC and archive consumer, ASan/TSan, native stack safety and
legacy schema regression gates remain open. No instrumented execution claimed.
The public facade is a development candidate, not final API or release
admission. Continue with D01 detailed schema diagnostics, preserving the
separate JSONPath gate; D02 and R01/R02 remain separate. No main merge,
branch-rule change, tag, publication or MCP dependency pin change.
