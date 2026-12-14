# Current combined-source qualification — 1.11 release

The 1.11 release has thirteen libraries plus CLI, fourteen DocC catalogs
(including JSONDSLCore), and zero external root dependencies. Exact discovery:
1,184 native / 1,168 Linux / 1,080 WASI functions; 408 native/Linux and 371
WASI parameter invocations; 74 native / 73 portable shared-state functions.
These are required inventories, not automatically inherited passes. Consult
[TestDiscovery.json](../Qualification/TestDiscovery.json) and the
[1.11 qualification checklist](../Qualification/Release1.11.md).

Native and Linux workflows start with a source-only preflight, then execute
their independent behavior, safety and composition lanes. Native additionally
requires docs, platform floor and archive reproduction. Automatic development
CI (pull requests and pushes to main) runs only the Apple lanes `apple`, docs
and platform floor on macOS, because Linux already qualifies behavior, safety,
composition and reproduction; manual dispatch and release/1.6 run the full
native matrix with the full archive. Canonical and legacy
protected check aliases require the complete execution matrix. WASI is an
explicit full-language SDK/host lane; a scoped wasm-qa run is not a full pass.
Publication and performance disposition remain maintainer-gated.

## Historical October 2026 consolidation

The 25 October2026 consolidation combines exact set/matrix, graph, Transform and
trusted-authored DSL and package-only store construction proposals. Required
discovery is 975 native / 959 Linux / 871 WASI functions, 390 native/Linux and
353 WASI parameter invocations, and 60 native / 59 portable sharing functions. These are required cardinalities, not observed passes.
All49 core cap probes,16 CLI metrics,126 restoration identities, public consumers,
ordinary compiler rejections and existing product lanes stay required. Twelve
library products have thirteen catalogs because JSONDSLCore has a shared reference
without an independently selectable product. See
[the source-bound contract](../Qualification/Consolidation2026.md).

The predecessor notes below are retained historical checkpoints; their counts,
partial scopes and green receipts do not qualify this combined source.

# Local NAV10 + NAV11 scratch seam (not a merge-qualified graph candidate)

This task-owned composite retains all NAV10 and graph source/test identities. Expected
union: 178 Inspection, 881 native / 865 Linux / 777 WASI functions; shared scopes
56 native / 55 Linux; unchanged 325/288 parameter counts and 49 caps/126 maintenance
identities. API union would be 1,239 (1,205 NAV10 plus graph34), subject to a fresh
compiler graph audit. The 22 harness tests retain both parents' assertions.
These are scratch expectations, not full platform/CI results. Neither PR #68 nor
store refs have been updated. G4 remains HOLD.

# NAV9 Branch B experimental qualification

Adds exactly46 package-only set/matrix/core functions: 825 native /809 Linux /
721 WASI, with unchanged325/288 parameter invocations. Inspection requires122
functions and sharing requires53 native /52 Linux (six Inspection). Exact P1
P01–P32, new SSET01–18/MAT01–18/CORE01–10 identities, all49 core caps and126
maintenance identities remain required. The harness now requires19 tests.

Native/Linux and focused Inspection also require the independent20-fixture
premise oracle, D0 full codegen (two positive/ten ordinary negative cases and
seven runtime cases/configuration), and private isolation consumer (six cases
per configuration/twelve negative codegen cases). Original reducer2-positive/
20-negative and public P1 consumer checks remain separate. Debug/Release/ASan,
strict-memory, thread sanitizer and supported portable lanes are required;
receipts establish actual passes, these counts only specify gates. The opt-in
public graph stays ten products/nine libraries, empty root dependencies and
Navigation56/Inspection95 declarations. Graph/store have no runtime qualification.
Branch A owns G4; no Branch B timing result or speed claim is inherited.

# NAV11 experimental graph qualification

The package graph/public API stays unchanged: nine libraries plus CLI; Navigation56
and Inspection95. Graph symbols are package-only. Exact discovery is 108 Inspection
functions including G01–G32, with five Inspection sharing functions. All previous
identities, 49 core cap probes and 126 maintenance witnesses remain required. Native
and Linux add the graph context and package-boundary codegen/runtime qualifiers;
the original two-positive/twenty-negative ownership matrix is unchanged. Exact
identities and genuine primary diagnostics are checked, including crash rejection.

The current source-bound receipts establish outcomes; the dated sections below
retain their original source scopes. Controlled performance remains HOLD.

# 1.7.0 candidate qualification authority

This candidate's exact discovery requires **802 native /786 Linux** functions,
325 parameter invocations each, and 52 native /51 Linux shared-state sanitizer
functions. It has ten library catalogs and eleven products, including the accepted
42-declaration JSONTransform facade over the unchanged compiler/VM. All 49 native
cap probes, 16 CLI metrics, 126 maintenance identities, pinned-suite policies,
public consumers and ownership/cardinality proofs remain required. Native has
four lanes (native/safety/docs/archive); Linux has behavior/safety on both supported
architectures, with composition separate and additive. Actual source-bound receipts
establish execution; discovery expectations and this page are not pass claims.

The [candidate contract](../Qualification/Release1.7.0.md) records loaded-host timing
and the explicit one-time P4 instrumentation waiver: events/bytes/overhead remain
unknown, not measured zero or a passed allocation gate. It preserves platform
claims, the original x86 planner incident and inherited NAV8 G4 speed-claim HOLD.
WASI Transform evidence is scoped; no full-root or mobile runtime pass is inferred.
Earlier sections below retain their historical source/count contexts.

# NAV8 Navigation V1 integration

Current required discovery retains 779 native /763 Linux /675 WASI functions,
325 native/Linux /288 WASI parameter invocations, 76 Inspection functions,
51 native /50 Linux shared functions, all 49 core caps and 126 maintenance
identities. Nine library catalogs and ten products remain. Native/Linux and
focused Inspection execute both the private invariant proof and public 16-case
projection consumer with 18 external negative codegen outcomes/three guide blocks.
The harness requires 17 negative/cardinality tests. Counts specify gates; actual
source-bound receipts establish passes. G4 stays HOLD, explicitly nonblocking
for this owner's guarded merge without performance claims.

Earlier sections below retain their original source histories.

# NAV6 integrated inspection candidate

Adds Inspection to schema-example-enabled main: ten products, nine libraries,
720 native / 704 Linux / 616 WASI functions, 48 native / 47 Linux shared functions.
All 49 caps, 126 maintenance identities and schema/composition lanes remain.
These are discovery expectations; receipts establish execution.

# Combined S3 / composition / Navigation qualification

The current inventory requires 695 Mac / 679 Linux / 591 WASI functions,
325 Mac/Linux and 288 WASI parameter invocations, 47 Mac / 46 Linux shared-state
functions, eight library DocC catalogs, nine products and all 49 unchanged finite
cap probes. Composition’s external five-function suite, eight classified capacity
cells and 11 ownership rejections remain additive. Native / native also executes
the focused composition lane; both Linux architecture jobs retain it.
The S3 public/ownership/matrix/lifetime gates and Navigation external consumer are
all retained. Counts specify requirements; source-bound receipts establish passes.
See [G8 reconciliation](../Architecture/Release1.6/G8Integration.md).

The following sections preserve their original increment histories.

# NAV5 public inspection candidate

The candidate adds JSONInspection as the ninth product (eight libraries plus CLI).
Its existing I01-I17 identities, root discovery, 49 cap probes and 126 restored
maintenance identities are unchanged. Native/Linux invoke the external inspection
consumer and compiled guide/negative import proofs through qualify_inspection.py.
Eight public DocC catalogues include Inspection. The original 2-positive/20-negative
owned-reducer code-generation matrix remains unchanged. Candidate qualification
must bind to current source; historical counts below retain their original scope.

## Experimental inspection branch

This isolated N2 branch retains the eight-product Navigation integration and adds
an experimental JSONInspection target, with no product. A0 adds eight Navigation
functions (47 total); I01–I17 add 17 inspection functions. Current roots are 622
native, 606 Linux and 518 WASI; parameters remain 325/288. Shared-state expectations
are 44 native/43 Linux, including I17. All 49 caps and 126 maintenance identities
remain mandatory. Native/Linux add the full-codegen ownership matrix: two positive
and twenty ordinary negative outcomes, with signals/assertions rejected. The
inspection lane enforces six commands including Debug/Release, ASan and strict
memory compilation. Earlier sections retain their original source identities.

# Native CI

## Reconciled Navigation and composition increment

Current source retains composition from main and adds the opt-in Navigation
product. The discovery contract requires 597 native functions, 581 Linux functions
and 493 WASI functions, including all 39 Navigation and 12 composition functions.
Parameterized inventories remain 325 native/Linux and 288 WASI. Shared-state
sanitizer expectations are 43 native and 42 Linux. All 126 restored maintenance
identities and all 49 public capacity probes remain mandatory. Full ASan uses the
current root inventory. Native has 33 commands, Linux 29; the separate composition
lane retains its nine commands, five external functions, eight capacity cells and
11 negative compiler cases. Navigation's focused lane retains five commands.
Seven public library DocC catalogues include Navigation. These are acceptance
expectations; source-bound receipts establish actual execution outcomes.

The following dated sections retain their original source context.

## N1 product-candidate increment

Promotion adds the JSONNavigation library product after a 56-declaration audit,
with a real external SwiftPM consumer in Debug/Release. Two new P07 tests preserve
source-admission-first precedence. Focused discovery is now 39 functions; all37
N1 identities remain. Exact roots are 585 native/569 Linux and 481 WASI, with the
same325/288 parameter inventories and42/41 shared functions. Seven public DocC
catalogues include Navigation; private borrowed interfaces are never public API.
Actual receipts establish passes. Earlier stage counts below retain their source.

## Experimental N1 branch

The Structural Intelligence branch adds exactly 37 Navigation functions and one
shared-root safety function, keeping every existing identity/case. Root expectations
are 583 native/567 Linux with 325 parameter invocations; TSan is 42/41. WASI's
separate core scope is 479 functions/288 parameters. No new public product is exposed.
`--lane navigation` checks focused discovery, Debug/Release, explicit strict-memory
compilation and the external compiler/consumer/experimental DocC audit. Native/Linux
include that consumer alongside their existing gates; all 49 core cap outcomes and
126 restored maintenance identities remain required. The following earlier counts
retain their original source context; actual source-bound receipts establish passes.

This main-based forward-port retains seven products and restores the entire
1.2.1 regression inventory. The experimental composition increment adds 12 functions; current native root discovery is 558 functions and
325 parameter invocations; Linux is 542/325. Full ASan uses the same roots;
TSan checks 42 native or 41 Linux functions. QA requires the original 145-function
maintenance subset. Exact per-module counts are in
[the discovery contract](../Qualification/TestDiscovery.json); parameter-function
identities remain independently checked from Swift Testing events. All 49 public
cap outcomes remain required. Native runs 32 commands; Linux runs 28. The 126
pinned maintenance function identities must all complete in full-root and QA runs. These are acceptance expectations, not a claim that
a pending run passed. The dated counts below remain historical stage evidence.

The restored ownership/reader probes identify only their own checkout; a clean
source archive outside Git reports null rather than failing or borrowing a parent
commit. Native/Linux also run the installed-resource consumer against intact,
missing and same-size-corrupt bundles. CLI source identity is checked before build.
Manual coverage lanes restore the complete instrumented-object denominator and
reject a deliberately incomplete export. They do not imply branch/MC/DC coverage.


The Native CI workflow uses GitHub-hosted arm64 `xcode-27` runners, documented
by GitHub as macOS 27. It selects the installed Xcode 27.2 toolchain and runs
preflight before any qualification. The actual OS, compiler, SDK and Xcode build
are recorded; macOS/SDK 27 and Swift 6.4 remain minimums.

Pushes to main and release/1.6, pull requests and manual dispatch run the source
preflight and six Native execution lanes (including composition and platform-floor).
See the [current gate migration](../Qualification/MaintenanceCI.md) for the
canonical final status contexts and the event-specific archive obligation.
The historical lane descriptions below retain their original scope except where
explicitly replaced by the archive scope split:

- Native: public inventory, manifest/dependency graph, release build, debug and
  release Swift Testing, six-library example, rooted JSON/JSONSchema consumer,

  release Swift Testing, public multi-product example, rooted JSON/JSONSchema consumer,
  public cap tests and pinned independent suites under an external timeout.
- Safety: full Address Sanitizer tests, targeted shared-state Thread Sanitizer
  tests, and strict memory safety compilation with warnings as errors.
- Archive PR: deterministic source archive, manifest verification, Git-free
  extraction, the Release public multi-product Consumer and a byte-equal rebuild
  after execution. Exact source and log identities and consumer completion markers
  are required. This is a scoped witness, not full native qualification.
- Archive release/maintenance: the same archive reproduction with the complete
  current native command list, including real ownership/reader probes. Explicit
  Native CI dispatch runs the full scope; the full receipt must bind to the exact
  candidate commit before release. Both extracted scopes require null Git identity
  and the same complete source manifest.
- Documentation: public symbol graphs, complete authored API/parameter comments,
  executed README examples, seven native DocC catalogs with warnings as errors,

  executed README examples, eight product DocC catalogs plus the shared DSL structure reference with warnings as errors,
  native static-hosting transforms and site route/asset checks.

Actions are pinned by commit. Jobs have read-only repository permissions and
checkout persists no credentials. Every lane uploads its receipts and logs even
on failure, with 30-day retention. No secrets, private records, local archives,
tagging, package-release publication or self-hosted workstation access is configured.

On `main`, a separate Pages job publishes the exact documentation artifact only
after the source preflight and all six Native execution lanes pass. Its narrowly scoped `pages: write` and
`id-token: write` permissions apply only to deployment. The `github-pages`
environment admits only `main`. PRs verify the site without publishing it.
The deployment runner does not establish any native gate; all compilation and
qualification occur on the supported Mac runners before publication.

Checkout reads the full branch history. The public inventory check rejects known
internal input paths in reachable history and tracked files outside the reviewed
source distribution, preventing an old-history merge from passing unnoticed.

Receipts include source content hashes and Git identity. Nonzero expected root
and consumer test counts are required. Corpus policy exclusions remain explicit.
A hosted preview-image change can fail preflight; repair the toolchain selection
only after inspecting the new image. Never lower the package baseline.

Timing qualification runs separately on an idle native host; shared hosted jobs
cannot establish a controlled performance comparison. The existing reviewed
streaming regression is documented in ../Performance/README.md.

Run locally with `python3 Scripts/ci.py --lane native`, `--lane safety` or `--lane docs`.
The first hosted result must be inspected before marking CI qualified.

## Linux development lanes

The additive Linux workflow selects the pinned official Swift 6.4.0 Ubuntu 24.04
multi-architecture image on ARM64 and x86_64 hosted runners. It runs `linux` and
`linux-safety` with separate runtime preflight, source receipts and exact test,
consumer, corpus and 49-cap discovery checks. SwiftData/Apple compiler probes
remain in Native CI. The existing required `Native / native`, `Native / safety`
and `Native / docs` names and protection settings are preserved. This workflow
does not publish artifacts to a release or deploy documentation.

Local ARM64 VM execution qualifies its observed Linux environment; an unexecuted
x86_64 job is pending evidence. Workflow preparation does not establish hosted
success. Read the [Linux contract](../Architecture/Linux.md) before extending
distribution, architecture or libc claims.

## Local WASI lane

`python3 Scripts/ci.py --lane wasm` requires the matching Swift.org 6.4.0 compiler,
SDK and WasmKit plus Node. It records cross-build and runtime outcomes separately.
Node executes the current 329-function/173-parameter portable root suites,
independent corpus policies and all 49 cap outcomes. Both hosts execute the frozen
public consumer; WasmKit retains its separately recorded 14-function consumer scope. The
[WASI contract](../Architecture/WebAssembly.md) defines host/safety scopes.
This local lane neither activates hosted CI nor substitutes for Apple/Linux gates.

## JSONHTML export development lane

`python3 Scripts/ci.py --lane export` requires 38 focused Swift Testing functions
in both configurations, 65 public consumer outcomes, eight artifacts, six pinned fixtures and three
Apple SDK declaration probes. It builds all five products in iPhoneOS and
simulator consumers. A bounded offscreen WebPage region experiment remains outside
the production API. The lane establishes native API/file transport and SDK builds,
not share sheets or receiving-editor UI. Explicit paginated PDF and simulator/device execution have separate materialized receipts.
Current root discovery is 343 functions on Mac (75 HTML, 47 DSL) and 329 on Linux/WASI
(61 HTML, 47 DSL). The focused export lane requires 38 functions on Mac. Thirteen Mac shared
functions, including independent PDF cancellation and DSL finalization, run under Thread Sanitizer. All 49 cap checks
and the 173 baseline parameterized invocations remain required.

## Structured Swift Testing receipts

Swift 6.4's supported event stream records discovered, started and completed
function identities and parameterized case completions. CI checks these identities,
exact bundle cardinality and every baseline parameterized function's count (173
invocations total), and rejects missing/duplicate/skipped/issue/malformed events.
Human console summaries are retained as diagnostics; observed hosted runs can
truncate those summaries even with exit zero. JSONL is split on LF so Unicode line
separators inside valid message strings are preserved. Nineteen harness regression
probes test these failures; they supplement the Swift Testing behavior suite.
This change does not reduce discovery, cases, sanitizer coverage or the 49 caps.

Historically, the styled RTF increment added five portable functions and one native decode/style
function, retaining all existing cases. Mac root counts are 107/51/14/12/11/47;
Linux counts are 107/51/14/12/11/44. Optional `qualify_rtf_runtime.py` executes the
public consumer on isolated iPhone/iPad simulators; SDK compilation is separate
from those outcomes and from physical-device/receiver UI qualification.

## Integrated 1.3 portable qualification

The five-product WASI lane requires six exact bundles: JSON 107, schema 51, private
regex 12, streaming 14, patch 11 and portable HTML 61. Its public consumer requires
14 functions and six explicit HTML/export outcomes in both Node and WasmKit. All
173 parameter cases, 49 cap outcomes, pinned independent suites and rooted vectors
remain required. The first failed inherited expectations are retained; no blanket
nonzero/exit-zero replacement is used. Real receiving-app and physical-device UI
observations remain separate from automated SDK/API and portable execution.

## S3 G1 focused native lane

`python3 Scripts/ci.py --lane schema-examples` checks the exact eight-product
manifest, empty dependencies, all 49 unchanged finite core policies, 21 functions
in JSONSchemaExamplesTests, all 69 existing JSONSchemaTests functions with their
12 exact parameter invocations, and the real standalone public consumer (12 cases and
2 expected package-boundary compiler rejections). This focused lane supplements
the unchanged required Native checks; it does not establish G7 platform release
qualification. It records source hashes, toolchain, commands, exits and events.

The full root lane now requires 440 functions on Mac (424 on Linux), with the
same 325 parameter invocations. TSan adds one shared-generator function for a
Mac total of 16. New tests are also included in the exact WASI bundle inventory;
changing an expected inventory does not claim a WASI execution pass. All 49 core
cap behavior probes, pinned independent-suite policies and existing discovery
checks remain required in the full lanes.

`--lane schema-examples-safety` supplements full safety with Release ASan (all
21 G1 functions), TSan (the one shared-generator function) and strict memory-safety
compilation of the new target and dependencies. Native Swift 6.4's observed
`--test-product JSONSchemaExamplesTests` selects the generated test product; this
does not add a public library product or change full-lane cardinalities. No
filtered lane substitutes for the full release/conformance/platform gates.

The schema-examples consumer qualifier preserves its 15 public cases/two compiler
negatives and additionally requires ten synchronized DocC snippets in two processes.
The docs lane checks those source bytes before compilation. Exact marker/cardinality
checks reject missing documentation outcomes; all 49 baseline cap probes and the
historical G6 requirements (96 generator/515 full-root/19 sharing functions).


## S3 G7 integrated qualification

The pre-composition S3 G7 exact discovery contract was 644 Mac / 628 Linux / 540 WASI functions,
325 Mac/Linux and 288 WASI parameter invocations, 45 Mac / 44 Linux shared-state
functions, and all 49 core cap probes. JSONSchemaExamples contributes 98 functions
and four sharing functions. All 126 restored maintenance identities remain required.
Earlier counts above describe their named historical increments.

`--lane schema-examples-qualification` composes the advanced lane with the fixed
64-schema public matrix: 512 seed/profile certifications and 64 known-invalid
mutations, replayed in two processes. Full native also runs that matrix and uses
one explicit root consumer scratch path for subsequent compiler/replay checks.
A broad nonzero test count cannot satisfy any lane. Incomplete generation and
independent-suite policy exclusions remain separate from evaluated successes.

G7 passed full default native from a Git-free extraction, full native safety,
WASI and the recorded Apple scopes. Linux preflight and Release build passed, but
the guest was interrupted for disk pressure before full tests/safety. Those gates
remain open; platform SDK compilation, simulator/device consumers and WASI do not
substitute for Linux results. See the [G7 record](../Architecture/Release1.6/G7Qualification.md).

## Experimental composition lane

`python3 Scripts/ci.py --lane composition` executes 12 composition functions in
Debug and Release, a distinct-package JSON/JSONSchema consumer in both modes,
five external reference-load functions in Debug/Release/ASan, eight separately classified scale cells,
and 11 compiler-negative ownership fixtures. It supplements the full native,
safety and docs lanes. On a CLT installation that does not discover TestingMacros,
set `SWIFT_JSON_TESTING_PLUGIN_PATH` to the installed testing plugin directory;
CI records the explicit `-plugin-path` arguments and preserves the original failure.
No language, SDK, platform, discovery or sanitizer baseline changes.

The focused composition lane runs as a separate execution job on Native and on
each Linux architecture; the final qualification contexts wait for it.
Its separate-package discovery is additive; all root and 49-cap expectations remain intact.
The qualification harness now has 15 regression functions, retaining its original 14.
See [composition qualification](../Architecture/CompositionQualification.md) for finite capacity outcomes.

## NAV10 public exact projections

The current source keeps ten products and the original Navigation56/Inspection95
public baseline, adding 33 authored set/matrix/error declarations inside Inspection.
Expected discovery is 130 Inspection, 833 Mac/817 Linux/729 WASI functions, with
unchanged 325 native/Linux and 288 WASI parameter invocations; shared scopes are
54 Mac/53 Linux. All 46 donor functions, 49 cap witnesses and 126 maintenance
identities remain required. Eight new public-only metamorphic/precedence/resource
functions and one shared-state identity are exact-count additions.

Native and docs also run the separate exact projection SwiftPM consumer, requiring
20 named outcomes in Debug/Release/ASan, three compiled/executed DocC fences per
configuration, 24 ordinary external full-codegen refusals and 0/16/128-sibling
logical access-cost witnesses. Original reducer ownership and package-only
comparison proofs remain separate. Donor type-invisibility probes become reducer/
accounting invisibility probes after deliberate public promotion. Source-bound
receipts qualify actual execution; these expectations alone are not passes.

For an ineligible timing host, `--lane wasm --skip-host-measurements` explicitly
records optional host samples as NOT RUN. It preserves every runtime/corpus/cap/
strict/ABI gate and the default lane's timing protocol. This flag grants no G4
PASS and produces no performance evidence.

## NAV11 public graph candidate

The owner-reviewed successor keeps all 32 original graph identities and adds 16
public scenarios (124 Inspection functions). Required roots become 827 native,
811 Linux and 723 WASI, with unchanged 325/288 parameter invocations. Shared-state
expectations become 53 native/52 Linux. The public graph qualifier executes 16
consumer cases in Debug/Release/ASan, three guide blocks/configuration and 26
ordinary external full-codegen rejections. The original graph boundary matrix
retains 18 negatives, replacing only obsolete invisible-public-type cases with
internal builder/query/stage access rejections. Reducer 2+/20-, helper 2+/8-, all
49 core caps and 126 maintenance identities remain. Harness cardinality is 19.
These are requirements; actual source-bound receipts establish results. No merge
or release follows automatically. Controlled G4 remains HOLD without speed claims.

## Dual DSL development qualification

`python3 Scripts/ci.py --lane dsl` runs all 47 actual-engine DSL Swift Testing
functions in Debug and Release, six intended-domain compiler rejections in both
configurations, qualified-name collision probes, native compiler scaling experiments
and the separate public consumer in both configurations. Native/Linux lanes also
require the DSL imports and consumer. Root discovery is 343 functions on Mac and
329 on Linux/WASI, in eight exact bundles; all 173 parameter invocations and 49
baseline metric probes remain unchanged. Native shared-state TSan discovery is
13 functions (12 portable), including independent DSL finalization with shared plans.

The P1.2 compiler experiment builds local variadic and pairwise builder modules
against the same real engine. Measurements retain host load and compiler RSS;
these do not imply runtime, staging-retention or caller-work guarantees.
