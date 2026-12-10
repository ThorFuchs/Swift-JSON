# D01 — Detailed Schema Diagnostics: architecture admission proposal

**Status: D01-A1–A7 RATIFIED BY MAINTAINER / STAGED IMPLEMENTATION AUTHORIZED / RELEASE ADMISSION HOLD.**
2026-12-09. Original design-only sprint on the exact Q03.3 development checkpoint
PR #118, commit `30f9760b063842ab7b330372aec50ff99bcfa3bb`, tree
`9585b938aa391bf11c8546fc58b62a958b8d6255`. Published stable remains 1.10.0.
No source, product, dependency, generated CLI identity, test inventory,
release or branch-protection change is proposed by this documentation PR.
Design admission has now been supplied by the maintainer; see section 10.

## 1. Mission, scope and authorities

The 1.11 [roadmap](../../ReleaseRoadmap.md) requires Basic and Detailed
JSON Schema output. Basic/Flag already exist. Add bounded Detailed output
for Draft 2020-12 using the existing evaluator, compiled offline graph and
annotation semantics. Do not introduce a second validator, replay the
instance to reconstruct evidence, change schema validity, add a dependency,
or implement Verbose, schema repair, localization, rendering/UI, other
drafts, or network reference resolution.

Normative target: [Draft 2020-12 core](https://json-schema.org/draft/2020-12/json-schema-core.html),
sections 7.7.1, 10.2–11 and 12.2–12.4.3 (2020-12 family, not a future output
vocabulary). Section 12 distinguishes flat Basic, condensed hierarchical
Detailed and uncondensed Verbose. Relative locations follow reference
traversal; absolute locations identify the actual dereferenced schema
resource and pointer. The pinned
[minimum output schema](../../../Tests/Fixtures/Schema/OutputSchema-2020-12.json)
Git blob `1eef288ae8d1de84f150669ef245b88a7f8dd707` is a shape oracle,
not a semantic hierarchy oracle: its basic/detailed/verbose definitions
all reference the same outputUnit. Require independently authored
exact-tree witnesses as well as schema validation. Do not infer semantic
conformance merely from passing that schema.

## 2. Source-bound findings

All paths below are relative to the exact base commit above. Findings are
static source inspection, not new execution evidence.

| Authority | Existing seam and constraint |
|---|---|
| Sources/JSONSchema/Evaluation/JSONSchemaValidator.swift (`c0d5e7b36817adb95614177408042c87a1a7ad56`) | Public facade creates one schemaEvaluation meter; package validate admits instance once and runs one evaluator. |
| Sources/JSONSchema/Evaluation/JSONEvaluationFrame.swift (`95190a70ce336ef4ed7512784c22060ed47e06f4`) | Lazy Step/Return continuations, one scheduled child at a time; frame carries actual instance, typed path, reference trace, dynamic scope and Outcome. |
| Sources/JSONSchema/Evaluation/JSONSchemaEvaluation.swift (`31a3f2759e091486926a9b0073ac5bc1171700e5`) | makeFrame 23–45, outputSize/locations 61–126, issue/annotation 127–179, applicator annotation 180–227, release/merge 228–248, initialize 249–283, trace/Request/accept 295–342, main evaluation loop 343–387, dispatch 388–550. |
| Sources/JSONSchema/Compilation/JSONSchemaPlan.swift (`cca928ac1bb5177ae5461d0c31c789e3d1646b74`) | Indexed immutable resources, node pointers, references and child keyword/token/target; dynamic resolution occurs at dispatch. |
| Sources/JSONSchema/Evaluation/JSONAnnotationState.swift (`7afa2d6de949db4288fe97b98231274315ff6e93`) | Evaluated-location sets own their metered state; they are semantic inputs for unevaluated keywords, not output diagnostics. |
| Sources/JSONSchema/Output/JSONValidationResult.swift (`043ace850d377719f03ef15427ce0d4cc6ff1d6d`) | Immutable verdict, flat retained issues/annotations, collection style and completeness. |
| Sources/JSONSchema/Output/JSONValidationOutputAdapter.swift (`4f0b6f8a7111698e34c4edd979ecf59c65e3af74`) | Separate bounded JSON materialization of retained result; no re-evaluation. |
| Sources/JSONSchema/Limits/JSONSchemaOptions.swift (`01dee00b8bdabe9727b6b0ed585b009ab6c0382a`) | Existing output, complete/bestEffort policy and independent collectAnnotations flag. |
| Sources/JSON/Limits/JSONWorkMeter.swift (`73b19cd18e2ca88c561a7e5d06f27008472793da`) | Noncopyable health, terminal require/adding/charge, shared cumulative work, live retention; annotationBytes has explicit live-state retirement. |

Current accept() discards invalid anyOf/oneOf branch Outcomes and retains
only successful branch evidence before the composition's final decision.
The final dispatch emits an aggregate issue on failure. contains also
keeps successful probes and discards failed probes. not discards its
child evidence and emits an issue if the child succeeded. if selects one
arm, merges only successful condition annotations, and does not report a
failed condition as a failing assertion. .finish discards annotations
from invalid frames. Therefore even perfect grouping of existing flat
issues cannot reconstruct actual lost causes or the application that
owned them. A compiled schema tree alone also cannot distinguish repeat
applications or dynamic reference targets. Neither is an acceptable source
of Detailed diagnostics.

Return alone is insufficient to identify every application: .reference,
.dependency, .condition and .propertyName do not carry the full keyword/
token/target. Capture identity from Request.child plus the actual parent
frame and target chosen by dispatch, not from Return or a pointer-prefix
heuristic. The compiler calls the evaluator directly for meta-schema
validation with flag and annotations disabled; keep that path legacy.
The package meter-borrowing validate overload must continue using the
caller's meter in existing composed operations.

### Existing qualification to conserve

The three root discovery maps each expect 79 JSONSchemaTests functions.
Existing EvaluationOutputTests, EvaluatedLocationTests, OperationalBranchTests,
SharedPlanConcurrencyTests and IndependentSuiteTests provide positive and
negative conservation controls. Preserve all prior fixture selections,
parameterized invocations, policy refusals and legacy outcomes. No new
claims about full hosted qualification: #118 Native queued and Linux running
at the initial read.

Source-level follow-up D01-L01 (not a confirmed executed defect): the old
outputWithReport adapter checks outputBytes through a local size advanced by
meter.adding; JSONWritingCursor.next does not itself charge emitted bytes
(the JSONWriter caller does). Reproduce the legacy reported count vs actual
default-writer byte length before deciding on a separately scoped correction.
Do not silently change old statistics in D01. The new detailed adapter must
charge actual bytes explicitly. Also examine pointer/URI scratch ownership
and existing annotation payload fidelity as baseline observations, not an
excuse to redesign the schema engine in this sprint.

## 3. Decision D01-A1 — additive public facade (recommended)

Keep JSONValidationOutput exactly flag/basic, keep JSONSchemaOptions' existing
initializer and stored fields, and keep JSONValidationResult and its rendering
behavior. A new enum case can break external exhaustive switches even though
additive to the declaration. Reject that option for this minor release.
Do not overload old output() to silently upgrade a flat result, and do not
infer a detailed tree after the fact.

Proposed signatures (design sketch, not source or API admission):

```swift
extension JSONSchemaValidator {
    public func validateDetailed(
        _ instance: JSON, against schema: CompiledJSONSchema
    ) throws -> JSONDetailedValidationResult
    public func validateDetailedWithReport(
        _ instance: JSON, against schema: CompiledJSONSchema
    ) throws -> JSONOperationReport<JSONDetailedValidationResult>
}
public struct JSONDetailedValidationResult: Sendable {
    public let isValid: Bool
    public let diagnosticsComplete: Bool
    public func output(limits: JSONLimits = .balanced) throws -> JSON
    public func outputWithReport(
        limits: JSONLimits = .balanced
    ) throws -> JSONOperationReport<JSON>
}
```

Consider the same convenience on CompiledJSONSchema only after the facade
review; it delegates, never owns another implementation. Explicit
validateDetailed selects Detailed collection regardless of options.output;
the latter remains the legacy mode selector. All other options, including
collectAnnotations (default false), formatAssertion, diagnosticPolicy and
limits, retain their meaning. Document that a valid result with annotations
not requested may contain no diagnostic leaves and still be complete.
The immutable detailed result has opaque package-private backing and no
public forging initializer. For 1.11 expose the structured tree via ordinary
exact JSON output and the existing core Pointer APIs, not a second recursive
public node model or unbounded traversal. A future typed tree view can be
additive if consumers need it. Existing flag/basic APIs remain available;
Detailed is not a new spelling of Basic. Do not promise conversion of new
Detailed evidence into byte-identical legacy Basic.

## 4. Decision D01-A2 — one engine, opt-in capture

Use one shared run loop; separate legacy and detailed adapters at entry
and result transfer. Proposed internal collection mode legacy vs detailed
is not a public enum addition. Preserve direct compiler meta-schema and
composition call signatures as legacy wrappers. No second instance
admission, pass over schema assertions, reference resolution, branch
execution or validation from the output adapter. Detailed capture must
not decide applicability, verdicts, reference targets, or evaluated sets.

Add package-private invocation-owned detail collector and per-frame
fragment ownership. Suggested seams:
- initialize/issue: observe the existing assertion's actual failure.
  Keep setting outcome.valid exactly once. Route failure to the chosen
  collector; do not collect flat issues as well as a detail copy.
- dispatch/request/makeFrame: record parent occurrence, applied keyword,
  token, actual chosen node, trace and instance path, at the same admission
  boundary as the child. No diagnostic tree for declarations never applied.
- accept: observe actual child verdict and attach/stage/retire its
  error or annotation fragment according to the disposition table.
  Preserve the existing semantic accept/merge/evaluated-state operations.
- composition/contains completion: use actual counters at the final
  decision to commit or discard speculative fragments.
- annotation/applicatorAnnotations: route existing annotation payloads
  and coordinates to the detailed owner instead of a duplicate flat list.
  Annotation computation remains authoritative, and its existing quotas
  apply even if output later omits a detail fragment.
- finish: discard irrelevant output polarity, close the occurrence, reduce
  structural wrappers and transfer the final selected fragment or root.
  Release abandoned payload/edge ownership; never return a partial
  successful operation on a terminal error.

Legacy mode must not allocate a detail collector, fragment or extra
metered capture step. Preserve existing legacy verdict, diagnostic order,
bytes, errors and report counters for identical options and source.
Detailed may require more work/retention, so finite-limit success is not
guaranteed merely because flag/basic succeeded.

## 5. Decision D01-A3 — occurrence ownership and reduction

Use a flat indexed internal arena or equivalent iterative forest of
admitted units. Each schema-frame occurrence, applicable keyword group
within that occurrence, and actual child application has distinct identity;
a group is scoped to its parent occurrence and keyword. Repeated property
patterns, repeated references and items at different locations never
coalesce by textual identity. Build links while the owning frames exist.
Keep candidate fragments local until their actual branch decision. Reserve
and charge slots, coordinates and child edges before insertion. Use iterative
cleanup/reduction/rendering; no recursive walk over an attacker-sized tree.

Proposed logical node fields: occurrence/owner identity (private),
polarity/validity, the three existing locations, optional error string or
exact annotation payload, ordered child links and completeness state.
Prefer lazy materialization of wrappers only when retained evidence needs
them. Schema and instance payloads are not copied wholesale. If reusing
arena slots, retire actual payload/edge ownership and retain the charged
capacity of reusable/tombstoned slots; no fictitious refund while capacity
is still owned. If compacting, admit both old and new storage while they
coexist. Keep identifiers private, not persistent source identifiers.

Build a schema-based hierarchy with actual applicator nodes, then reduce
bottom-up: prune payload-free structural nodes without surviving children,
replace a payload-free complete unary structural node with its child,
preserve branching nodes and meaningful local payload. Keep the root
always, with empty relative keyword/instance pointers. A leaf with a real
error or annotation is not an empty structural node. A node with a local
payload and child units is not merely a structural wrapper; keep both.
Coalesce a reference application wrapper with its dereferenced frame at
identical occurrence coordinates, not two indistinguishable unary nodes.
The minimum draft does not prescribe an error vocabulary, ordering or
every reduction corner case; the above is the proposed deterministic
Swift-JSON policy. Lock it with exact-tree tests before implementation.

Order follows existing deterministic evaluation/child schedule, including
object insertion order and schema member order where the engine uses them.
No sorting by URI, pointer or message and no deduplication. Use valid
root => annotations, invalid root => errors; no successful branch's
annotation output in failed root, no failed speculative branch errors in
successful root. This is Detailed, not Verbose. Maintain real local payload
alongside retained children as necessary. Provide a bounded stable keyword
or aggregate-reason message; no copying instance contents or unbounded
message generation.

Illustrative authored output policy, not executed: for two failed array
items under a referenced schema with multiple causes, retain groups when
they contain multiple surviving errors. For a single surviving child of a
purely structural items/properties group, collapse that group but retain
the child's full traversal and absolute locations. A root false boolean
is a real root error; it never disappears as an empty wrapper.

## 6. Decision D01-A4 — dispositions at the semantic boundary

| Application | Commit to Detailed on success | Commit on failure | Actual authority |
|---|---|---|---|
| Boolean schema / assertion / format / pattern | No synthetic success leaf; applicable annotation only | Local actual assertion error, including false-schema case | initialize / issue |
| allOf | Successful annotations, when requested | Failed child causes, no annotations | accept .composition, actual verdict |
| anyOf | All successful branch annotations; discard losing errors | Zero matches: all failed causes; local aggregate reason if necessary | accept and composition completion |
| oneOf | Exactly one successful branch's annotations | Zero matches: failed causes; multiple matches: intrinsic exclusivity error at oneOf, not unrelated losing errors | composition match counter |
| not | No child annotations/errors when child fails | Child succeeds: local not failure; no successful child as error | accept .composition(.not) |
| if / then / else | Successful condition annotations when overall valid; only chosen arm evaluated | Chosen arm failures only; false if is a branch decision, not an error | accept .condition / chosen continuation |
| properties / patternProperties / additionalProperties | Successful applied child and own applicable aggregate annotations | Actual failing applications, preserve overlapping pattern occurrences | .property requests and accept |
| propertyNames | Successful child annotations as existing policy | Actual failed name validation; retain existing key-addressed instance pointer convention | .propertyName request |
| dependentSchemas | Applied triggered dependencies only | Actual failed dependency applications, not absent triggers | .dependency request |
| prefixItems / items | Successful applied child and existing aggregate annotation | Failed index applications | .item request |
| contains / minContains / maxContains | Matching child annotations and existing contains annotation | Too few: intrinsic count failure at contains plus relevant failed probes; too many: intrinsic count failure, no irrelevant losing probes | .contains matches / final bound comparison |
| unevaluatedProperties / unevaluatedItems | Actual applied children and aggregate annotation | Actual failures only on selected unevaluated locations | Existing evaluated sets, never detailed capture |
| $ref / $dynamicRef | Actual successful target output | Actual failed target output | dispatch's resolved target and dynamic scope |

Use the same assertions, numeric compare, vocabulary decisions and evaluated
state as legacy; do not infer why contains failed from a post-hoc count of
retained nodes. Capture the min/max decision at the existing comparison.
The first public version places the aggregate reason at /contains as in the
current engine; separate min/max keyword location enhancements are outside
this proposal. Cases with empty probes or missing substantive child causes
need a real aggregate error, not an invented assertion at an instance
location never evaluated. For best-effort omitted causes, report omission
rather than inventing replacement errors. All speculative output costs
already charged remain charged even when their fragments are discarded.
An unproductive reference, backend error, cancellation or resource
refusal remains operational, never an assertion or false child.

## 7. Decision D01-A5 — location fidelity

Reuse the existing typed paths, trace and canonical URI/Pointer encoding.
For a child, keywordLocation follows actual traversal including every ref
step and exact child token. instanceLocation follows the current instance
path. absoluteKeywordLocation uses the node actually applied (including
dynamic target), the canonical resource URI, and its resource-relative
schema pointer; never a guessed lexical reference target or traversal
trace substituted for the dereferenced pointer. For structural keyword
groups, use the actual parent's keyword declaration coordinate; for a
coalesced reference/target occurrence use the dereferenced target coordinate.
Root uses empty relative pointers and its compiled root resource coordinate.
Reuse the compiler's existing synthetic urn:swift-json:root identity for
anonymous documents if emitted; no external resource or new fetch is implied.
Ensure actual reference-origin units have absoluteKeywordLocation in the
required cases; retaining it more often is permissible.

Preserve decoded scalar spelling, RFC 6901 escaping, URI fragment escaping
and nested resource boundaries. Required/dependentRequired errors point at
the actual object being tested, not at fabricated nonexistent properties.
propertyNames uses existing key-addressed path with explicit documentation
that the evaluated subject is the name string, not that property's value.
Do not expose actual values in error payloads. Validate repeated reference
routes with equal absolute locations and unequal traversal paths; validate
repeated same-schema array applications with equal schema path and unequal
instance paths; ensure each remains its own occurrence. No source-map or
JSONPath dependency added to JSONSchema.

## 8. Decision D01-A6 — finite resources and honest incompleteness

One existing noncopyable JSONWorkMeter per evaluation; every capture,
location encoding, append, merge, discard, reduction, transfer and
cancellation checkpoint belongs to that invocation. Do not introduce new
public resource metrics, reset counters, change health, or swallow a caught
terminal meter error.

| Metric / contract | Proposed detailed accounting |
|---|---|
| workUnits / evaluationWorkUnits | All additional owned scans, links, location encoding, pruning and cleanup, inclusive in existing total/domain quotas. |
| evaluationFrames | Existing actual evaluation frame/scope boundary. Use iterative collector traversals; charge their explicit stacks and live capacity, not pretend the schema depth is the output depth. |
| retainedBytes | Admit live logical unit slots, edge/list slots, coordinates/payload ownership, scratch, free-list capacity and final transferred result before growth. Specify numeric weights in D01.1, based on existing JSONLogicalWeights; no RSS guarantee. |
| issues | Count admitted substantive error records (assertion and aggregate); structural wrappers do not fake issue counts. Do not refund discarded branch issues. |
| diagnosticBytes | Conservative cumulative admission of detailed optional records, structural wrappers, coordinates and bounded error payload, including a positive fixed cost per node/edge. No quota refund on pruning/discard. Exact weight formula to be specified and measured before code admission. |
| annotationEntries / annotationBytes | Existing annotation and evaluated-location semantics, including actual live annotationBytes retirement; no weakened semantic/annotation quotas, no second payload accounting/ownership. |
| pointerTokens, pointerBytes, key/stringBytes, maxDepth, nodes, arrayItems, objectMembers | Existing location/core capacities for relevant constructed values. Renderer checks actual JSON output depth/cardinality, not just evaluator frame depth. |

Complete policy: throw on insufficient requested diagnostic capacity,
including relevant or speculative evidence being captured before final
branch selection. No special catch converts operational failure into
ordinary invalidity.

BestEffort: only nonterminal optional issue/diagnosticBytes capacity
omissions are permitted, consistent with the legacy contract. Compute
checked sizes and verify remaining quota *before* terminal require/charge
or ownership mutation. Overflow, other resource failures, annotation
exhaustion, cancellation, backend and configuration failures still throw.
Do not catch and continue after a meter is poisoned. Keep completeness
state with the candidate fragment and polarity; propagate omissions only
through surviving/relevant branch decisions. If a necessary wrapper
cannot be admitted, drop its whole fragment, not silently reparent
orphan leaves to a misleading group; if a retained group lost children,
do not perform complete unary-collapse as though omitted causes never
existed. The root is fixed mandatory result scaffolding, charged to live
retention/work; optional quotas can be zero. If all relevant output is
omitted, return the actual verdict and an empty corresponding collection
with diagnosticsComplete=false. Preserve independently required evaluated
locations even when diagnostic output is omitted. No annotation payload
fabricated to fill gaps. Strict and best-effort both produce complete
semantic verdicts only when the operation returns successfully.
A partial diagnostic tree is explicitly incomplete, not claimed to be
complete Detailed evidence.

Materialization is a separate public operation, like existing Basic:
one new core meter for that independent call, not another meter inside
validation. Reuse shared bounded construction, exact JSON and writing
cursor helpers; iterative postorder, no recursive output descent or
unmetered array/object construction. Count actual emitted bytes under the
default compact writer via charge(.outputBytes) for each byte during
bounded measurement, with no second validation or serialization buffer.
Report exact output-byte count, enforce N/N-1, and bound actual output
depth, members, array items, nodes, annotation payload and live ownership.
Document that outputBytes measures this default representation, not every
later formatting option. Rendering exhaustion always throws, even when
collection policy was bestEffort; never silently truncate JSON. Output
root includes valid, keywordLocation, instanceLocation, optional
absoluteKeywordLocation, diagnosticsComplete, and the appropriate
errors/annotations collection (or a real local payload as applicable).
diagnosticsComplete is an explicitly documented extension, not a new
standard format. The existing official shape fixture permits extensions.

## 9. Implementation work packages — conditional on design admission

D01.1 — conservation baseline and capture skeleton.
Establish exact preimage legacy flag/basic result, diagnostics and
statistics witnesses, external exhaustive-switch/init function-type
consumer probes, and D01-L01 observed status. Define the concrete
collector slot/edge/payload weights and reserve/retire contracts. Add
opt-in collector ownership and shared loop entry/exit. First local
assertion/boolean witnesses with no behavioral change in legacy mode.
No public exposure yet.

D01.2 — application identity and branch dispositions.
Integrate Request identity, actual target coordinates, applicator groups,
candidate commit/discard and existing annotation payload transfer.
Cover all table rows and both polarity transitions. Exercise nested,
repeated and dynamic references, conditions, contains, unevaluated
dependencies, overlapping patterns and name subjects. Verify no second
root admission and no diagnostic-driven verdict or semantic annotation
change.

D01.3 — condensed output and facade.
Implement iterative reduction and exact bounded JSON construction,
completeness/strict handling and additive APIs after approval of A1–A6.
Use the actual output schema and exact authored trees, including root
false, empty valid, single child collapse, multi-child group, local payload
with children and partial output. Update public symbols, docs, independent
consumer, discovery and CLI source identity exactly. No stable API freeze
or version/tag action.

D02 — independent qualification (not performed in this sprint).
Use the pinned external Draft 2020-12 validity corpus with the existing
selection and named policy exclusions unchanged. Compare successful
Detailed verdicts to baseline Flag/Basic and independent expected validity;
record operational refusals separately, never counted as passes. Add
independent authored semantic fixtures (and pin authoritative published
output examples where appropriate) for every application decision and
location/reduction rule; schema-only validation is insufficient.
Use separate explicit expected trees for both valid and invalid outcomes.
Include nested multi-branch cases that expose information legacy Basic
discards. Preserve exact existing Basic/Flag snapshots and public
exhaustive-switch probes. Test outputBytes actual N/N-1, diagnostic zero,
exact one-less thresholds for issues/diagnosticBytes, annotation and work
refusal, retention lifetime/cleanup, all-omitted and partially retained
groups, irrelevant omitted branches, cancellation during active capture,
post-admission operational failures through all applicators, repeated
materialization and concurrent independent plan/result use.
Run existing independent schema/format/regex, meta-schema/compilation,
provider-bridge, composition, JSONPath CTS and full root qualification;
supported Swift 6.4+ Native, Linux ARM64/x86_64, WASI, strict-memory,
ASan/TSan, platform-floor, DocC, archive, consumer and stack boundaries
remain required. Exact discovery and parameter inventories, explicit
coverage and no new skips. Reconcile R01 Developer Kit and R02 full
versioned archive only after D02 and JSONPath admission.

## 10. Maintainer review ballot — D01-A1–A7 ratified

| ID | Recommendation to ratify |
|---|---|
| D01-A1 | Additive validateDetailed API and opaque result; preserve legacy enum, options, signatures and no public recursive tree model in 1.11. |
| D01-A2 | One engine, one root admission, opt-in occurrence capture; legacy path and semantic authority unchanged. |
| D01-A3 | Iterative ownership-aware arena/forest; actual applicator groups; prune/collapse only structural wrappers, retain root and meaningful local payload. |
| D01-A4 | Adopt branch-specific disposition matrix and aggregate count/exclusivity/not error policy; not Verbose. |
| D01-A5 | Use actual traversal and dereferenced resource coordinates; preserve key-addressed name convention and document synthetic anonymous resource identity. |
| D01-A6 | Preserve strict versus best-effort contract, relevant-fragment completeness, separate bounded materialization, no new metrics or hidden quota reset. |
| D01-A7 | Authorize D01.1 then D01.2 then D01.3 only after review; D02 and release remain independent gates. Treat D01-L01 as a separate reproducible legacy question. |

**Review outcome: RATIFIED, 2026-12-09.** The maintainer explicitly approved the
seven decisions and the staged implementation, including reproduction and
correction of D01-L01 where confirmed. The original proposal remains preserved
at #119. This ratifies the architecture, not unimplemented code, final API,
platform qualification, a merge, tag or publication. D01.1–D01.3 remain staged;
D02 and release admission are independently gated.

## 11. D01-L01 — reproduced and narrowly corrected (2026-12-09)

**REPRODUCED / FOCUSED DEBUG RED-GREEN PASS / FULL QUALIFICATION OPEN.**
Exact locally reconstructed original #119 tree `87ab3d00bb9018e5b078890422edf65cac3a7aef`: 1610 entries
after substituting the verified remote architecture-document blobs for the
older/missing local copies. Local isolated Swift 6.2.1 Linux x86_64 package
extends the existing minimal JSON/Regex/JSONPath build with the actual
JSONSchema source, Draft2020-12 resources and its tests. Committed manifest
and product graph unchanged.

Before correction, the new output accounting test ran against original
production bytes: Flag invalid 15, Basic invalid 227, Flag valid 14,
Basic valid with Unicode/escaped/nested annotations 398 compact UTF-8 bytes.
All four reports incorrectly claimed zero. The exact byte limit admitted
the output and one less refused it in each case. Baseline Debug exit 1
with exactly four count mismatches (log SHA-256
`23fe9ae7c9319e3bac7d2716330a83b621c7bd778569bae5c6f59cd2637c6056`).
Replace only the uncommitted local size progression in outputWithReport
with meter.charge(.outputBytes) after the same charged cursor step.
No rendering algorithm, value, validation counter or public signature change.
Corrected focused Debug exit 0, two test functions passed, all four reports
now equal the default compact writer's actual byte counts, exact and one-less
boundaries pass. Log SHA-256
`f61068d1964fd37d9aaa6737be37d3ef8b6b0b501f672f2dc2e935c9cbdc3e43`.
This is an intentional correction of the legacy output-construction
outputBytes statistic, not a change to evaluation statistics or byte policy.

D01.1 conservation reference captured **before production edit** in a
separate Debug execution, exit 0. Seven cases, two modes each: false schema,
repeated references, anyOf success and failure, contains failure,
conditional, and best-effort omission. Fourteen byte-exact TSV rows pin
verdict, completeness, ordered issues and annotations, default-writer JSON,
accounting version/domain, all 49 validation counters and peak retention.
Original snapshot SHA-256
`1b15dee944e83a9f0bf93ea1d8e92dffb7d3de76c35ddefe1520a353e8f7d5f4`;
test compares actual UTF-8 bytes to the retained fixture with no writeback.
Baseline capture log SHA-256
`40b1239234b2036bcdfeabbea7f57d45d1805b0b082b846c8f7406a52f0bc0bb`.
All fourteen remain exact after correction. The initial optimized baseline
build and retry exceeded the local execution window during build (retry
exit 124); no optimized baseline test result claimed.

Git-free source-preflight exit 0, all four commands passed; local
architecture documents were older/absent. 39 harness tests, 19 event checks
retained. TestDiscovery adds exactly two non-parameterized schema functions
to the three root inventories (79 to 81). CLI identity regenerated with the
original generator: `sha256:573de628b8684df82e28bb0631d31179c9e96011ca7754deafe86ec5d1b5a358`.
The six local code/test/metadata changes form exact candidate tree
`bf256dbaec99331280ff3c55c997757007b3ce7c` with the original remote docs substituted.
The architecture ratification and this record are the only additional
documentation delta. No full root/Swift 6.4/platform or sanitizer
qualification inferred. No public Detailed implementation in this L01
checkpoint; continue D01.1 capture on a separate stacked PR.

## 12. D01.1 — legacy conservation and internal leaf capture (2026-12-09)

**INTERNAL_CAPTURE_CANDIDATE / FOCUSED_DEBUG_PASS / FULL_QUALIFICATION_OPEN.**
Exact base L01 PR #120, commit `939fb5717d4982642820c1e6f97b5d19d53af4cf`, tree `b67816df8d628f769d10c2a371d186ab3637c05d`.
Ten locally checked source/test/metadata deltas compose candidate tree
`a70d85aa13a18077dd519f0cb17769afffddaa85` with the verified remote architecture documents substituted.

One shared existing evaluator loop now has a private collected-result
discriminator. All legacy entry points retain their previous signatures,
including the compiler meta-schema and existing caller-meter route. Legacy
frames have nil detail; no extra metered capture, collector allocation,
instance admission or duplicate issue list in legacy mode. The detailed
test entry point admits the instance once under one schemaEvaluation
meter, uses the same run loop and routes actual failures at issue() before
the legacy flag/basic choice. It does not collect duplicate flat issues.
The evaluator still determines semantic validity; capture only records
its evidence. Root and leaf coordinates come from the existing location
authority. No public API change.

D01.1 deliberately admits only the internal leaf scope: no requested
annotation output, no compiled child or reference edges. A defensive
dispatch guard refuses unexpected child applications. Unsupported scopes
throw outputUnavailable, not a purported complete detailed result.
The actual root unit is mandatory and has index zero. False Boolean
schema error is a payload on that root; local assertion failures are
ordered child units. A true schema or successful local assertions require
no artificial success leaves. Each unit contains exact instance, traversal
and absolute keyword locations, validity, optional error keyword and
ordered integer child links. No recursive owning tree, whole-instance
payload, second validator, rendering or public result exposure yet.

Concrete leaf accounting: 64 logical retained bytes per unit (including
its child-list header), 16 per child edge (existing arraySlot weight),
and the existing metered location/key builder's charges. Root scaffold
is mandatory retained/work, not optional diagnosticBytes. Every retained
substantive failure charges one issues unit. Reuse the legacy conservative
outputSize coordinate estimate (starts at 64; adds escaped coordinates and
keyword allowance) and add a 16-byte diagnostic allowance for each
assertion child edge; the false root has no child edge. Charge before
insertion; no duplicate root coordinate construction for false Boolean.
Work includes capture insertion, omission and finalization. Best effort
only preflights optional issue/diagnostic capacity before meter failure,
marks the fragment incomplete and retains the actual verdict. Other
quota failures propagate. Finish mutates the owned fragment in place
before transfer, rather than mutating a second COW copy. No slot retirement
or speculative branch ownership is implemented in this slice; those
contracts are D01.2. No native allocation/RSS or unrestricted stack claim.

### Executed evidence

Local Swift 6.2.1 Linux x86_64 isolated manifest retains actual JSON,
JSONPath, JSONRegexRuntime and adds actual JSONSchema, official
Draft2020-12 resources and its tests. Committed manifest stays 6.4.
Initial combined debug run compiled and passed several tests, but crashed
with signal 11 inside JSONWorkMeter initialization of a pre-cancelled task
(log SHA-256 `880f01ab812073759aee76095cf60afc0aac3c078be2f56a7a28cc41fc974f6b`).
The new detailed entry point explicitly checks Task cancellation and
limits before the noncopyable meter initializer, as in JSONPath;
no legacy entry, core or test assertion changed to avoid that path.
This is an observed unsupported-toolchain failure, not a determination
of supported compiler behavior. Final focused Debug exit 0, 6/6 test
functions, log `b90e97b6034f5c3459f1422f0b41e37b6e20081ec2774a5a515319834b3c5b87`.
Four new capture functions cover ordered type/const/pattern/format
causes, false and true root, exact locations, once-admitted source nodes,
five exact/one-less quotas, zero/partial best-effort issues/diagnostic
capacity, terminal retention refusal, unsupported-scope refusal,
pre-cancellation and eight independent concurrent outcomes.

Separate actual Debug regression filter exit 0, 17/17 functions including
all six D01/L01 tests and eleven existing schema output, evaluated-location,
branch, concurrency and policy-ledger functions. Log SHA-256
`26cb5589b6eb6e28db1505eddae0d023c515c51c50c979b103b5a0a078853045`.
The original 14 validation snapshot rows remain byte-identical including
all 49 counters and peak retention. No legacy issue/annotation/validity
drift in those witnesses. First broad run (explicitly excluded the two
large independent validity-suite functions) timed out exit 124 and
encountered a missing local Documentation symlink for the policy-ledger
test. The symlink was corrected; the policy test passed in the targeted
17-function run. No full schema-suite result claimed.
Independent unchanged query/regex Debug filter exit 0, 76/76 functions,
753/753 CTS, zero exceptions; log
`836e7f0c4e4e208a1917827c65427a961f48472102800def8bfa1e83f21e0ca2`.
The optimized original baseline attempts timed out in compilation;
no D01.1 optimized execution or full-root qualification claimed.

A new independent consumer source D01LegacyAPI.swift is invoked from
the existing Examples/Consumer main and preserves the exact five-parameter
JSONSchemaOptions initializer function type and exhaustive two-case
JSONValidationOutput switch. Direct Swift 6.2.1 typecheck with distinct
package name d01_external_probe and actual built module, exit 0, no
diagnostics. Whole-root archive/platform consumer execution remains open.

Git-free source-preflight exit 0, 4/4 commands, 1615 locally enumerated
files (one missing architecture document, other record older), 49 finite
metrics, 39 harness tests, 19 event checks; log
`eb79beb153f706f25fc8b10de6a8b18561c310044dc88e725ed0faad05f15d66`.
Substitute verified remote document identities to reconstruct exact
1616-entry candidate. No reachable history proof. New discovery counts:
85 JSONSchemaTests in each root map (79 at original design baseline,
81 after L01); add one shared schema concurrency function to both
shared-state maps, counts 72/71 native/portable. Root expectations
1160/1144/1056 Native/Linux/WASI; unchanged parameter inventories.
Original CLI identity generator verified
`sha256:40b30f517be37a258421774af25ca563f7ff5e4a28d4670274d5557b37d38a62`.
No new dependencies, product/manifest or public declaration.
No ASan/TSan or Swift 6.4+ qualification inferred.

Next D01.2 actual child-application identity and per-keyword/branch
disposition including annotations and speculative ownership/retirement;
D01.3 iterative reduction, renderer and additive facade; D02 independent
semantic/validity and full supported-host gates. No merge, branch rules,
tag, release or SDK pin change.

## 13. D01.2A — actual application and error-polarity capture candidate

Staged implementation split inside ratified D01.2: A implements error-only
occurrences/dispositions; B must transfer annotation payload ownership and
annotation-polarity lifetimes. D01.2A internal entry explicitly refuses
collectAnnotations. D01.1's leaf-only entry retains its original scope refusal.
No new public API or rendering is admitted.

One invocation arena, integer handles, actual Request.child identity and
resolved frame coordinates. Lazy per-parent keyword groups stage losing
branch causes and select at existing anyOf/oneOf/contains decisions. Losing
not/if probes are retired, reference applications coalesce with their resolved
frame. Direct applied child failures are grouped without coalescing distinct
occurrences. Too few contains matches retain failed probes plus the intrinsic
local error; too many discard probes. If contradictory bounds both fail,
retain the failed minimum probes. Existing semantic accept remains authoritative.

Version-two slot reservation 96 bytes, existing positive edge weight. Slots
remain reserved after retirement; payload/edge ownership is abandoned before
release. Internal omitted-group bookkeeping carries completeness only if
the group survives. Structural wrapper diagnostic admission is lazy and
cumulative; no speculative issue/work/diagnostic refund. No annotation or
reduction claims. Sparse retired slots are not output nodes: only root-reachable
indices are candidates for D01.3. Qualification of exact live ownership and
all policies, dynamic references, deep nesting, active cancellation,
N/N-1 thresholds, and annotation transfer remains open.

Authored three internal regression functions; discovery +3 across all root
maps. Execution and native qualification not claimed in this record.

### D01.2A candidate admission status — HOLD

Candidate authored against the exact D01.1 parent
`e16bc8f26636a4236c0cb4f31901c3fac43d09de`. Source identity regeneration is **not complete**:
the isolated execution environment has Swift 6.2.1, but no repository
checkout or outbound Git access. The GitHub connector can inspect blobs;
both whole-manifest and smaller-batch attempts exceeded its tool-call
limit. The previous generated CLI identity is deliberately not represented
as a new identity. This draft must not be merged or admitted with a stale
identity. Regenerate with `python3 Scripts/generate_cli_identity.py`,
check with `python3 Scripts/generate_cli_identity.py --check`, then run
source preflight and the D01 targeted Swift tests, legacy conservation,
discovery and the existing schema qualification. Do not waive identity
or CI checks. No native test results are attributed to D01.2A.

The 88-function inventory is an authored discovery expectation, not an
executed receipt. Dynamic-reference, deep nesting, active cancellation,
exact resource-boundary and ownership tests remain required. D01.2B,
D01.3, D02, integration and release admission remain open.

### D01.2A-R1 — source identity recovered from CI source custody

Native CI run 48404463369 source preflight passed public_check, then failed
the stale CLI identity check (job 148662776976, artifact 16336315011).
All downstream execution was skipped. Linux CI run 48404463361 likewise
failed source preflight; no Swift test execution is claimed.

The downloaded native receipt records the synthetic merge commit
9ad2a4b788d64e7d9c7288953b7092f24aec3240. Git object inspection confirms
that its tree is exactly the candidate tree d8a4cc8b403e167a0fd42c9fc823ea3d46b5c476.
The receipt's 1616-path manifest SHA-256 was independently recomputed:
3fe8cc4c834d4d89f6c9cfffd4d32eacdaf7a4b34b3e24af3b5f3fca2e825fbc.
Filtering the receipt to Package.swift plus Sources (excluding DocC
catalogs and the generated identity), sorting by path components as the
existing generator does, and hashing the 248 formatted source records
produced 15f6dae5f99d51bdd609141751a42b4143c6169170f165f94a9d0ae25f28b3c2. The generated identity has been updated accordingly.
No generator, CI or protection changes; no manual waiver. This recovery
changes only the generated identity and this architecture receipt.
The existing independent generator check and all downstream native/Linux
qualification must still execute successfully on the recovered head.

## 14. D01.2B — annotation capture and polarity ownership candidate

Stacked on the source-preflight-qualified D01.2A-R1 head
8e4fe45ccebf73dfeba490a76f70705a6e1253c1. Full execution of A is still pending. No public API,
reduction, renderer, release or independent D02 admission.

The single arena now holds exact JSON annotation values with polarity.
Per-parent keyword groups are keyed by both application and polarity;
reference attachments defer completeness transfer until final frame
selection. Valid frame retains annotations, invalid frame retains errors.
Discarded speculative groups never propagate omission to the surviving
polarity. Existing condition, not, anyOf, oneOf and contains decisions
control disposition, not diagnostic evidence. Aggregate annotation and
child applications share the parent-keyword group when present.

Annotation entries/bytes retain their original semantic Outcome accounting
and branch lifetime, even for best-effort omitted output. Actual retained
payload/coordinate ownership belongs only to the arena: the temporary
applicator payload reservation is transferred once or abandoned, never
duplicated into flat annotations. Slot logical reservation increases from
96 to 112 for the additional payload field. Optional diagnostic-byte
admission is separate from semantic annotation quota; structural and
payload costs remain cumulative. Retirement releases retained output
storage; semantic annotation-state releases stay with Outcome.
The internal full-capture entry does not alter the previous leaf-only and
error-only stage guards.

Three authored test functions cover selected polarity, exact actual
reference/aggregate coordinates and payloads, and omitted output with
preserved annotation quotas. Root discovery expectation 91. Execution,
resource boundary/lifetime audit, native and independent D02 qualification
remain open; no new tests are claimed as run.

Source identity was computed from the same exact 248-record R1 receipt
manifest, after checking SHA-256 preimages for all three changed source
files and substituting their newly authored UTF-8 byte digests.
Candidate identity: 5582fb76f5e55fe1ddc0dc86fb32ad41978462e0287c9a688a88048d07cc5f40.
The existing source-preflight generator independently checks this value
on the new tree. No workflow or protection changes.
A-R1 Native and Linux source preflights both passed (runs 48405576998,
48405577026); downstream execution was queued or running at handoff.

## 15. D01.3 — condensed output and additive public facade candidate

Stacked on D01.2B a38bf8bf8d9313959b8be68e359fb921c7e1c17b. Source preflights for A-R1 and B
passed, and A-R1 Linux ARM64 composition passed at the initial read.
Downstream native and full Linux execution remains open.

Additive public JSONSchemaValidator.validateDetailed and report overload
delegate to the existing single-meter capture route. Immutable Sendable
JSONDetailedValidationResult owns the opaque captured fragment and offers
bounded output and report methods. Legacy enum, options, signatures and
output implementation remain unchanged. No CompiledJSONSchema convenience
is added in this phase; the ratified validator facade is sufficient.

Rendering is an independent core-meter operation using the existing
bounded member/string/object constructors and exact writing cursor.
A lazy iterative postorder stack visits reachable occurrences only,
collapses complete payload-free unary wrappers without a second tree,
keeps the root, local payloads and incomplete groups, and admits child
array slots, actual nested container depths and annotation values. A
frame may contain both a local payload and child output units.
Default compact output bytes are charged exactly, without allocating a
second serialization buffer. The root diagnosticsComplete extension
is preserved. Rendering exhaustion is terminal even after best-effort
collection.

Four authored test functions cover exact root/condensation and partial
trees, intrinsic payload plus children and actual reference locations,
minimum output-schema shape and exact annotations, and bounded output
including N/N-1 bytes, depth, width and quotas. Expected schema discovery
is 95 across all root maps. The schema-only specialized lane's obsolete
79 literal is replaced with the existing exact root-count contract;
parameterized expectations and all checks remain enforced. The independent
archive consumer gains a public Detailed API probe while retaining its
legacy initializer and exhaustive enum checks. DocC documents opt-in
usage, resource domains and output-byte semantics.

Execution and public/release admission are NOT_RUN for this candidate.
D02 independent semantic/corpus qualification, dynamic references,
deep/cancellation/concurrency, resource lifetime and platform/archive
qualification remain open. No merge, publication, version change or
dependency-pin change.

Source identity custody: B native source-preflight artifact 16335517295
(run 48406533563, job 148670224411) records 1616 source inputs, status
passed and unchanged inputs. Receipt commit 7b8558521f34c0b047037e51df44481c6cb908d7
has exactly the D01.2B head tree 7f71d5ee5f92f2774908996cf578b62c81bfd94e.
Independently recomputed the receipt manifest digest and the 248-record
generator input identity, then checked both changed source preimages and
substituted the two new byte digests. Candidate identity:
fae8c5243386b07e9b55676ced8b28fe13e69c591adf91a9a9d44b40ead45d07.
The existing CI generator must independently verify it on the new head.
No source-check waiver or workflow/protection changes.

## 16. D02-R0 — recover the JSONPath public graph qualification boundary

On D01.3, both full Linux Debug and Release test commands passed on
ARM64 and x86_64: 1,154 functions (95 schema), 408 parameterized case
invocations per configuration. Composition and Linux safety passed on
both architectures. The full Linux qualification remained red at the
JSONPath public API gate, consistently on D01.2A-R1, D01.2B and D01.3.

Exact evidence: Linux run 48408073571, x86_64 job 148675887189,
artifact 16337863622. Receipt commit 300f1b83bee3cce16bd5c4a5557db18c933a15ac
has exactly D01.3 tree cbfdc4711278184ab889b7294164de794e7edb7f.
The receipt's 1,617-path source manifest was independently hashed and
matched f22b2b4610af5bb0ab453dad10ae09d729070609901bf7d88ef35cf3ae22697f.
The consumer passed all eight cases in each configuration. Debug graph
and all ten Debug negative probes passed. Release graph extraction
succeeded; its 28 symbol identities match Debug exactly, including all
22 authored symbols. Swift 6.4 omitted all Release source locations.
The prior authored filter therefore incorrectly selected zero symbols,
before running Release negative probes.

Recovery is confined to the independent Python graph verifier: authored
inventory remains exactly 22 unique paths; location-independent selection
rejects unknown owners, visibility, duplicate identities/paths, unknown
declarations, missing documentation and parameter documentation. Only six
explicitly known compiler-provided members can be excluded, with verified
memberOf/sourceOrigin and synthesized identity or the exact raw-value
initializer identity. No generic exclusion of unlocated symbols.
The recovered verifier was replayed against both archived actual graphs:
2 positive checks and 7 adversarial graph mutations passed/rejected as
expected. Full Debug/Release symbol identity parity was observed for
all 28 symbols. One authored harness regression adds seven mutations;
the harness inventory moves from 39 to 40. The full Python harness and
new CI execution are not claimed as run. The public gate marker, 16
runtime cases, 22 authored symbols and 20 negative compiler probes remain
unchanged. No Swift production source, CLI identity or workflow change.

## 17. D02.1 — independent pinned-corpus qualification candidate

D02.1 independently enumerates the external Draft 2020-12 manifest
(commit 5b0ee1613e45fcc2bddac00e07c19cd49b00d8a8), the existing
ResourceSelection registry inventory and the exact 37 case IDs in the
policy ledger. All three new test functions fail closed on missing,
duplicate or unaccounted group/case IDs. Required 1,301 / optional
semantic 125 / optional formats 874: 2,300 admitted cases; no new
exclusions. Expected compiled groups 384 / 42 / 28. Existing Flag
corpus tests and fixture bytes remain unchanged.

Each admitted case checks the external expected verdict against Flag,
Basic with annotations, Detailed without annotations and Detailed with
annotations. Both Detailed results are materialized through the public
API; an independent JSON walker checks polarity, root completeness,
locations, nonempty complete error evidence and exact annotation
occurrence multiset against successful Basic output (scalar-exact
coordinates, JSON payload, multiplicity, no ordering assumption).
Default compact writer byte counts must equal the reported outputBytes.
A D02_CORPUS_RECEIPT per category separates completed cases, mismatches,
operational refusals and policy exclusions. Expected total workload per
build: 9,200 evaluations, 4,600 Detailed materializations; these are
targets, not executed results. Resource refusals never count as passes.

Three new root test functions; exact JSONSchemaTests inventory 98 across
native, portable and WASI maps. No changes to production sources,
generated CLI identity, external fixtures, policy exclusions, legacy
test bodies, workflows or rulesets. Execution of D02.1 is NOT_RUN on
this candidate; CI must establish actual outcomes. D02.2 independent
exact semantic/coordinate oracles (including dynamic targets),
resource-lifetime, deep traversal, active cancellation and public
concurrency qualification remain open, as do Native, full Linux,
archive and release admission. No merge, tag or publication.

### D02-R0.1 — harness inventory synchronization

D02.1 Native run 48416048235 and Linux run 48416048120 both stopped
at source preflight; public inventory and CLI identity checks passed.
Native job 148704292200 artifact 16340381728 command-02.log records
40 harness tests, 39 successful, one failing. The new optimized
location-elision graph regression passed. The sole failure was
test_exact_discovery_rejects_missing_duplicate_and_changed_parameters:
its positive example still asserted 39, whereas ci.py correctly
requires 40. Update the positive fixture to 40 and explicitly reject
both stale 39 and 38. No acceptance criterion is relaxed. Full Swift
D02.1 execution remains NOT_RUN on the original head; the repaired
source preflight and full qualification require a new CI receipt.

## 18. D02.2 — authored exact semantic, ownership and execution oracles

Stacked on D02.1-R0.1 3adc96cc37f6aff80150a709436ab59d087d9620. Native and Linux source preflights
passed on the recovered base (runs 48416431974 and 48416431908);
full execution was queued/running at initial read. Corpus completion
and the recovered JSONPath gate are not yet claimed.

Ten additional independently authored test functions, in two files:

- Actual dynamic anchor override in a nested resource, two repeated
  dynamic applications and a separate external-resource override with
  the non-overriding base as a verdict control. Exact URI, traversal
  and instance coordinates are independently specified.
- Repeated reference applications preserve multiplicity, scalar-distinct
  composed/decomposed keys and RFC 6901 escaping.
- Eleven negative disposition vectors with and without annotations
  (22 evaluations): allOf/anyOf/oneOf/not/if, overlapping patterns,
  propertyNames/dependentSchemas, contains and unevaluated locations.
  Expected error identities and ordering are not inferred from Basic.
- Exact evaluated-location annotation witnesses for successful alternatives,
  contains, prefixItems and unevaluated object/array applications.
- Productive recursive depth 24: 49 expected evaluation frames; compare
  unary condensed output depth 3 with branching output depth 49 and 25
  distinct errors. Exact evaluationFrames and output maxDepth N/N-1.
- Inclusive strict capture boundaries (issues, diagnosticBytes, workUnits,
  evaluationWorkUnits, peak retainedBytes) for a discarded losing branch;
  annotationEntries and annotationBytes boundary checks and best-effort
  omission without semantic quota bypass.
- Synthetic arena ownership ledger with independently reserved payloads,
  exact before/after live bytes, tombstoned slot/edge ownership and no
  refund of issues/diagnosticBytes/work. A real evaluator witness audits
  reachability, unique ownership, retired storage and minimum live charge.
- Active capture cancellation using the existing package checkpoint
  observer and observed progress/issue count; require terminal cancellation
  and independent re-use. Also pre-cancelled output and subsequent re-use.
  No claim of an active renderer cancellation rendezvous.
- Operational regex, numeric and nonproductive-reference refusals cannot
  become branch verdicts even in best effort.
- 32 concurrent mixed invocations on one shared compiled plan and repeated
  materialization of shared immutable positive/negative results, including
  independent output refusal and re-use. Add this exact function to the
  existing shared-state/TSan filter and both exact shared inventories.

Discovery: 98 -> 108 JSONSchemaTests functions; 4 -> 5 shared schema
functions (native and portable). No parameterized invocation changes.
No production-source change, CLI identity change, policy/fixture change,
workflow or protection change. This commit is a test-only qualification
candidate. The new tests are NOT_RUN until CI executes them. Do not treat
an assertion of a desired invariant as evidence that the implementation
already satisfies it. A failure is an implementation or oracle finding
to investigate, not grounds for deleting tests or relaxing admission.

## 19. D02.3 — active output cancellation and qualification closure protocol

Stacked on D02.2 b127a9eefcb2eb39d80c4a653cf2948e4afdca02; exact base tree 910a5d6b507816d7c9dff84b7e218dfc46d7472e.
Observed D02.2 Native/Linux source preflight success, with 40/40 Python
harness tests and unchanged CLI identity. D02.1-R0.1 Linux composition
and safety passed on ARM64 and x86_64 at the latest read. Full D02.1
and D02.2 Linux execution still running; Native execution queued.
No corpus, full Native or new-head qualification is claimed yet.

The remaining deterministic active materialization cancellation gap is
addressed with one package-only borrowed-meter entry on the existing
JSONDetailedValidationResult. The public outputWithReport delegates to
this exact path with its existing independent core meter. Construction,
condensation, default-writer byte measurement, final checkpoint and
cumulative accounting remain in one implementation. No public hook,
second renderer, artificial delay, callback API or budget reset.

The new qualification function compares complete public and borrowed-meter
results/statistics, then self-cancels deterministically using the existing
invocation-local meter observer in two distinct phases. Construction
must have admitted a nonzero strict subset of nodes and zero output bytes;
byte measurement must have admitted all nodes and a nonzero strict subset
of final output bytes. Both must fail before result publication and preserve
terminal meter health; independent materialization of the same captured
result must replay the original bytes and statistics. The test uses a
quantum of one and independently checks the default writer's byte count.
Two phase-specific D02_OUTPUT_CANCELLATION markers carry observed and total
work, terminal=1 and replay=1. Marker presence alone is not admission:
the test must finish without issues, skips, or duplicate executions.

Exact discovery 108 -> 109 root schema functions and 5 -> 6 shared schema
functions (native/portable); unchanged parameterized counts. Add the exact
new function to the existing shared-state/TSan filter. These are authored
oracles; local complete Swift qualification and new-head CI are NOT_RUN.

### D02 admission checklist — no inferred or partial PASS

The following obligations must be evidenced against one immutable candidate
source tree, not a combination of incompatible successful heads. Earlier
runs remain regression evidence only. A merge-test commit is acceptable
only if its tree equals the candidate tree; record both commits and the
source manifest. Do not waive a failed/skipped gate or reclassify an
operational error as a valid or invalid schema outcome.

1. Source custody: exact commit/tree, full hashed source-input inventory,
   generated identity, public check, Python harness and testing-event
   harness pass; unchanged inputs and no outstanding source differences.
2. Corpus: all 2,337 discovered external case IDs reconciled with exactly
   37 existing policy exclusions; three D02_CORPUS_RECEIPT categories,
   exactly once per full schema execution: required 1,301 / 384 groups,
   optional 125 / 42 groups / 37 excluded, formats 874 / 28 groups.
   Each category completed=observed, mismatches=operational=0; four
   evaluations and two output materializations per completed case.
   Preserve existing independent Flag tests and legacy conservation.
3. Authored qualification: exact D01/D02 test identities and successful
   completion, including all ten D02.2 functions and the D02.3 active
   output test. Check both active phases, ownership, N/N-1, actual dynamic
   coordinates, deep recursion, concurrent reuse and terminal failures.
   Verify the full root discovery maps, parameter counts and shared filter;
   a green aggregate count cannot substitute for a missing named test.
4. Supported execution matrix: Linux ARM64/x86_64 Debug/Release, safety
   and composition; Native Debug/Release, ASan/TSan, composition, docs,
   platform-floor and archive-pr as applicable; preserve WASI and strict
   memory safety obligations. Record actual completed run/job IDs, attempt,
   source tree, artifact identities and hashed receipts. No queued,
   in-progress, skipped or cancelled job can satisfy a mandatory gate.
5. JSONPath independent gate: both configurations, 16 consumer checks,
   22 authored public symbols, 20 negative compiler probes, one exact
   success marker. Recovered graph replay alone is insufficient.
6. Final D02 disposition: review every remaining mismatch, failure,
   unexpected skip or missing receipt. Only explicit admission after
   all obligations pass allows R01 integration/Developer Kit work to
   proceed as a qualified baseline. R02 exact versioned source/archive
   replay and human-gated release publication are separate; no main
   merge, downstream pin, tag, or publication is authorized by D02.3.

Evidence at handoff: D02.3 candidate is NOT_RUN. Do not fill the checklist
from expected test counts, local source review, or earlier successful
source preflight alone.

Source identity custody: native D02.2 source-preflight artifact
16341097226 (run 48417401360, job 148709165061) records 1,620 unique
source inputs, passed status and unchanged inputs. Receipt commit
ff8bc9097fb430e12cf70bb05551655cd3089cdf has exactly the parent tree
910a5d6b507816d7c9dff84b7e218dfc46d7472e. Independently recomputed
manifest SHA-256 8dc77062c6166b18aa5f80720a8ccc39862fa17203981c60bcc6ba859f8527a4
and the 248-record generator input identity fae8c5243386b07e9b55676ced8b28fe13e69c591adf91a9a9d44b40ead45d07.
Checked the sole changed source preimage
4ba4459991f2fb526cd268ebd416c6b11bb4becb59179378d5443708144b045a;
new source digest d4687b315f31d8a446596ce88d7a8e4d2b4ce0c4bc24b902fed143cf09ff7c09.
Candidate identity: f3c408e7ad0778020cfba8aa25662e5b8a7eb44262cd12b753268fac3d7e99a7.
The existing CI generator must independently verify it on the new head.

## 20. D02-R1 — explicit EOF for CLI qualification subprocesses

Parent D02.3 head e1826f5ddf4993379a12223d2460dfbd9e0f5cf2, tree d9fd4b9b7bb7fc21860694950c776867ce29013f.
Official GitHub Actions Native run 48419373613 and Linux run 48419373449
both completed successfully; all mandatory jobs passed. Native docs
publication was skipped as intended for a pull request. Full Debug and
Release root commands passed 1,184 functions on macOS and 1,168 on each
Linux architecture, 109 schema functions and 408 parameterized calls
each. The recovered JSONPath public qualification and CLI limits gate
passed on all three platforms. WASI and full versioned archive release
reproduction remain separate obligations.

Operator-supplied local macOS replay on the exact same head/tree,
Python 3.15.3, independently passed source preflight, release build,
both full root commands, JSONPath public API, CLI and CLI integration.
Native command 12 terminated with subprocess.TimeoutExpired after 30 s
at explicit-rounded-report, before generating the CLI limits receipt.
This was not a measured resource assertion failure. Later native
commands and local safety were not executed by the stopped replay.

The two report probes inherited the parent's stdin, unlike the other
four subprocess call sites. The existing CLI contract intentionally
drains/checks unconsumed input even with -n (Release1.4/CLIReference.md).
The operator repeated the unchanged CLI limits harness against the
already built binary with stdin redirected from /dev/null and obtained
33/33 passed, failed=0, metrics=16. Replay receipt binary SHA-256:
f8437677dba77d7247403bbeae5ead9184873851b96d3088ce8bd4cc2efa1ed0.
Original local failure and successful replay were preserved separately.
This is operator-provided evidence, not a local execution by the
repository editor.

Correct only the two missing stdin policies to subprocess.DEVNULL.
The four existing explicit input fixtures, 30-second per-probe deadline,
all 33 expected outcomes and the sixteen resource metrics are unchanged.
Add a Python harness regression requiring explicit stdin ownership at
all six call sites (four fixture-input sites, two EOF-only report sites)
and testing the EOF policy with a nonempty inherited input sentinel.
Harness discovery advances exactly 40 -> 41; both the CI expectation
and its positive/negative self-check are synchronized.

No change to any Swift source, package/dependency pin, CLI source
identity, workflow, branch protection, test exclusions or existing
semantic or budget policy. This is a separate stacked recovery candidate;
the previously qualified D02.3 head remains intact. Full new-head CI
and admission remain pending. Do not equate the predecessor's PASS with
integrated qualification of the changed harness source tree.
