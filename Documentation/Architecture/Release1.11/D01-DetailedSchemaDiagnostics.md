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

## 13. D01.2 — application identity, branch disposition and annotation ownership (2026-12-09)

**INTERNAL_CAPTURE_CANDIDATE / FOCUSED_DEBUG_AND_RELEASE_PASS / FULL_QUALIFICATION_OPEN.**
Exact D01.1 base PR #121, commit `e16bc8f26636a4236c0cb4f31901c3fac43d09de`, tree `db8440caaa94551c547081dd06aebc079aba3179`.
D01.2 production/test/metadata tree with original architecture record:
`4b92dc79f3b304a8618f0b100faf788899b6445d`. No public Detailed API, condensed rendering, product graph,
core, JSONPath or regex-runtime change. D01.3 and D02 remain independently held.

### Implementation

The single existing run loop now admits the full internal capture scope through
validateDetailedCaptureWithReport. The previous internal leaf-only witness
remains for D01.1 stage/conservation tests. Root admission occurs once; legacy
entry points, meta-schema validation and borrowed-meter routes still select the
unchanged legacy collector. Every detailed invocation owns one private scratch
arena and uses the existing noncopyable JSONWorkMeter. Each actual child
application obtains an occurrence ID from the resolved Request.child target,
keyword/token and existing instance path/trace. A schema-frame root and a
parent-owned keyword group are different occurrences. Reference targets attach
directly at their actual traversal coordinates; no guessed reference target or
second reference wrapper. Group identity is scoped to the owning frame, never
a global pointer or URI key. No re-evaluation or second semantic authority.

Observe child verdicts at return and composition/contains decisions at the
actual counters. For ordinary groups preserve failing children or successful
annotations as appropriate. For anyOf zero matches and oneOf zero matches
retain failed causes; if retained causes exist no redundant aggregate error is
invented. For multiple oneOf successes discard speculative children and record
the real exclusivity issue. Contains too few retains failed probes and its
aggregate error; too many retains only the aggregate issue. Successful contains
retains matching annotation evidence. Negation discards its child and uses the
actual not issue if needed; false if selects the else arm, not an error. Preserve
the actual chosen then/else, overlapping pattern applications, triggered
dependencies, prefix/items and unevaluated locations. The existing semantic
Outcome/evaluated-location operations remain unchanged. Actual annotation
payloads from the existing producer are routed into the arena rather than
duplicated as a flat list, including group-local aggregate annotation alongside
successful children. Invalid completed frames discard successful annotation
evidence. No default insertion or instance payload copying.

### Ownership and limits

A scratch arena slot reserves 128 logical bytes (64 unit plus scratch
metadata); transferred result units reserve 64, child edges 16. Coordinates
use existing admitted location-builder deltas. Existing generated and output
annotation reservations transfer to the owning unit, with separate live
annotationBytes; annotationEntries remain cumulative. Group lookup and branch
selection, explicit drop traversal, and final transfer charge work. Internal
root/group scaffolds are charged as live retention; optional structural output
wrappers charge conservative diagnosticBytes (existing coordinate estimate plus
edge) when selected, not as invented issues. Assertion/aggregate payloads
charge issues once; annotation output adds its conservative diagnostic admission
while preserving required annotation budgets. Scratch paths and old/new arrays
are admitted while live. Tombstone slot capacity stays charged until the whole
arena is relinquished; detached subtrees iteratively release their owned
coordinates/payload and edges, and their live annotationBytes. Neither issue/
diagnostic admission nor work is refunded. Transfer visits only retained units
in deterministic preorder and remaps links; old and new slot/edge reservations
coexist until transfer, while immutable payload ownership transfers once.
No recursive owning diagnostic tree; no native allocation/RSS claim.

Omission state is polarity-local. A losing branch's omissions cannot make a
successful anyOf incomplete. A selected empty incomplete fragment propagates
its incompleteness but is not published as fabricated output. A required
structural wrapper that cannot fit optional diagnostic capacity loses the entire
fragment, not just its coordinate; partial retained groups mark completeness.
Complete policy retains terminal diagnostic failure, even for speculative
admission; best effort catches only the nonterminal optional issue/diagnostic
capacity preflight. Other quotas, backend/cycle errors and cancellation throw.
Full reduction (including preserving incomplete unary wrappers), exact rendered
shape and independent semantic/validity corpus remain D01.3/D02. Group lookup
cost, physical stack/platform limits, arena safety and further cancellation
boundaries require D02 review; no complexity or universal conformance claim.

### Executed focused qualification

Local Swift 6.2.1 Linux x86_64 isolated manifest with exact JSON, JSONSchema,
JSONPath and JSONRegexRuntime source targets and official schema resources.
Committed manifest remains Swift 6.4. Reconstructed all 1616 base entries
against `db8440caaa94551c547081dd06aebc079aba3179`, substituting the verified remote architecture
records for the older/missing local copies. The initial six D01/L01 tests
passed unchanged; twelve-function run then passed before adding the direct
arena ownership witness. Its first compile used an incorrect JSONPointer
initializer label; corrected test-only to parsing:. Final actual runs:
- Debug targeted 24/24 schema functions, exit 0, log SHA-256
  `031c80175705fd519ac7c07ceac1aac195fedf3a8b85327dd37baec7bf88aa04`.
- Optimized Release same 24/24, exit 0, log
  `970d6de21ded14fffbd6c6094ca4a1064d29a0d2dd614bf79288997f9f61894a`.
  Seven new D01.2 functions, six retained D01/L01 functions and eleven
  existing focused schema regression functions, including the three
  parameterized operational-alternative invocations. All 14 byte-exact
  legacy validation snapshots, 49 counters and peak per snapshot, preserved.
  Four corrected L01 output counts remain 15/227/14/398.
- New witnesses pin exact internal six-unit anyOf error and annotation
  trees, oneOf zero/one/multiple, allOf, min/max/empty contains, selected
  conditions and negation, all listed object and array applications and
  unevaluated semantics, repeated references with distinct traversal/instance
  coordinates, and dynamic override resource authority. The dynamic case
  requires /next and /$ref/properties/next/$dynamicRef/required with
  https://e.test/override#/required (not the initial base resource).
  Compare ordinary completed verdict to separate flag execution in the
  authored vectors. Exact and one-less limits for five metrics, zero/partial
  optional diagnostic quotas, retained incomplete group and omitted wrapper,
  irrelevant branch omission, terminal annotation and regex/cycle errors,
  pre-cancellation and eight concurrent independent outcomes.
- Direct arena witness: reserve 476 logical bytes, discard losing 20-byte
  payload and 16-byte edge, retain 440 including the tombstone; transfer
  two 64-byte units, one 16-byte edge and 40 payload bytes = 184. Retained
  annotation state 30, one annotation entry, one issue and 50 diagnostic
  bytes unchanged after losing-error retirement. This is a fixed logical
  ownership witness, not RSS measurement.
- Actual query/regex Debug 76/76, CTS 753/753, exit 0, log SHA-256
  `133e498465e466a32b867149317805b7af6c84cc2d73c7008751b38cbd66839a`;
  optimized Release 76/76, CTS 753/753, exit 0, log
  `09b51e53c69c8455306cc4a000c00c9d29b64f270d7322d90ff316a993fad2e5`.
  Both CTS counts include 270 invalid, 483 evaluated, 9 alternative-order
  cases, zero exceptions. The query production bytes are identical.

New exact JSONSchemaTests root inventory 92 (85 -> 92); root expectations
1167/1151/1063 Native/Linux/WASI. Add the new shared-plan test to shared-state
filters and both counts 73/72. Existing parameter inventory unchanged.
Original CLI identity generator verified digest
`sha256:6816cfe058a64e544e25cd6f755fb7f03e24c2d73c51a5db556bd92df1f7a582`.
An initial transport mismatch for the arena blob was rejected before branch
creation and corrected to exact locally tested blob
`774d4a938d1a585a21fc96caaf2ecc3fdf62453e`. All eight source/test/metadata
changes match the locally checked tree. No supported Swift 6.4+ whole-root,
independent schema corpus, active mid-capture cancellation, instrumented
sanitizer, public API or release admission is inferred from these local tests.

## 14. Separate Q03.3 supported-host symbol-graph gate correction (2026-12-09)

**REPRODUCED HOSTED GATE FAILURE / EXACT ARTIFACT REPLAY PASS / LOCAL CONSUMER PASS /
NEW SUPPORTED-HOST EXECUTION OPEN.** Scope: qualification scripts only;
no JSONPath, JSONSchema, JSON core or regex-runtime source change in this
second commit.

At the D01.2 checkpoint, PR #121 Native 48395081562 remained queued.
Linux 48395081470 completed failure: both core lanes reached
Scripts/qualify_jsonpath_public.py after the preceding root Debug/Release
commands; both safety lanes, composition lanes and source preflight passed.
The core lanes failed at the JSONPath public qualification, not at a
D01.2 execution. Downloaded exact artifacts:
- x86_64 16331880966, ZIP SHA-256
  `b2b0b5604f3b8c6c517f37ce1d7662ced2509b57111bae2dbcabfeff00762653`.
- ARM64 16332221129, ZIP SHA-256
  `062c1f49340355a4056a19f00c3baecd8360e20e929e021e0f5eb97648b1a4a7`.
Both match published artifact digests. Both receipts report the same
public-inventory refusal after successful optimized symbol extraction.
The actual graphs each contain 28 public entries, including 22 authored
and six known synthesized/inherited entries. The optimized compiler
omits all source locations, but not declarations or comments. Original
verify_graph falsely classified no authored symbols when location was
absent. Reproduced: old gate accepts both Debug graphs and rejects both
Release graphs. Actual graph SHA-256 identities:
| Host | Debug | Release |
|---|---|---|
| x86_64 | `22cfbd9a817a487c0143d7c79bf685d330b699d5bd81ff69dca8bf55d5929e75` | `47d1be266d16ff37ab09cf608de019ce0ad9b7e675617a3b3910fc86685d4609` |
| ARM64 | `58f635a8c2b5ace010567a2bfe528b229d3d3b90bc85aa5c98b890a7cd06c7d2` | `377dd082b6d4ee0888f926ef94e55754c47a366a5ac5ac9e2d72390dc993a612` |

Correct only the qualification assumption. Exact expected public path
inventory (22 authored + explicitly enumerated six synthesized/inherited),
unique precise identifiers, public visibility, synthesized marker except
the implicit raw-value initializer, Debug authored source locations,
authored documentation and parameter comments remain enforced. The
optimized graph requires a previously verified Debug reference and
exactly matching compiler identifiers, kinds, declaration fragments,
function signatures and generics. No generic removal of unknown symbols
or weakening of the consumer/negative-probe marker. Both original
hosted graph pairs pass replay under the corrected gate; no new
supported-host full runner pass inferred. The prior hosted Release
negative probes did not run after the old inventory refusal.

Extend the existing Python gate regression with locationless graph
positive, missing Debug locations and absent reference refusals, and
six mutations: missing/extra symbol, changed identity/signature,
missing documentation, and unexpected authored synthesized member.
Same 39-function Python inventory. New actual isolated Swift 6.2.1
Linux x86_64 complete local JSONPath public runner exit 0, 27 commands,
16/16 positive consumer cases, 20/20 intended compiler-negative probes,
22 authored symbols in each actual graph. Receipt SHA-256
`651b4e26f876a6f54c1492d72dc1100715385dc36c0028ddb634f99c59bc45da`.
Temporary isolated manifests use tools-version 6.2; committed manifest
unchanged. This is separate from the historical artifact replay and
not a Swift 6.4 hosted pass.

Final Git-free source preflight exit 0, 4/4 commands, 39 harness tests,
19 event checks, 49 finite metrics. Local public check enumerated 1616
files (one architecture record absent/other older); reachable history
NOT_RUN. Log SHA-256
`43fa75c9369203e0f7ecb41137e06bec5c021c1930cb1f144187276a895060ae`.
Substitute verified remote original document identities to reconstruct
the complete 1617-entry code/test/metadata tree
`36a01cd6c2512d906a36275bffdc499db7d8b3bd`. All ten changed/new local file blobs are exact; this
appended record is separate. All prior stable release tags, main and
existing PR heads remain unchanged. D01.3 and D02, supported-host CI,
ASan/TSan, WASI, native stack/floor, complete Schema conformance and
final release admission remain open.
